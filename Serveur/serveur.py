"""Récepteur local pour les acquisitions du mode passager (Python 3)."""
import argparse
import json
import math
import sqlite3
from datetime import datetime
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from uuid import UUID


def nombre(point, cle, mini, maxi, facultatif=False):
    valeur = point.get(cle)
    if valeur is None and facultatif:
        return None
    if type(valeur) not in (int, float) or not math.isfinite(valeur) or not mini <= valeur <= maxi:
        raise ValueError(cle)
    return valeur


def mesure(point):
    if not isinstance(point, dict):
        raise ValueError("objet attendu")
    identifiant = str(UUID(point['id']))
    mobile = str(UUID(point['mobile']))
    instant = datetime.fromisoformat(point['instant'].replace('Z', '+00:00'))
    if instant.utcoffset() is None:
        raise ValueError("instant sans fuseau")
    return (identifiant, mobile, instant.isoformat(), nombre(point, 'latitude', -90, 90),
            nombre(point, 'longitude', -180, 180), nombre(point, 'precision', 0, 100000),
            nombre(point, 'vitesse', 0, 1000, True), nombre(point, 'cap', 0, 360, True))


class Reception(BaseHTTPRequestHandler):
    def repondre(self, code, valeur):
        data = json.dumps(valeur).encode()
        self.send_response(code)
        self.send_header('Content-Type', 'application/json')
        self.send_header('Content-Length', str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if self.path != '/etat':
            return self.repondre(404, {})
        with sqlite3.connect(self.server.base) as db:
            total, mobiles = db.execute('SELECT COUNT(*), COUNT(DISTINCT mobile) FROM positions').fetchone()
        self.repondre(200, dict(mesures=total, mobiles=mobiles))

    def do_POST(self):
        if self.path != '/positions':
            return self.repondre(404, {})
        try:
            taille = int(self.headers.get('Content-Length', 0))
            if not 0 < taille <= 8192:
                return self.repondre(413, {})
            ligne = mesure(json.loads(self.rfile.read(taille)))
        except (ValueError, KeyError, TypeError, AttributeError, OverflowError):
            return self.repondre(400, {'erreur': 'Mesure invalide'})
        try:
            with sqlite3.connect(self.server.base) as db:
                db.execute('INSERT INTO positions VALUES (?,?,?,?,?,?,?,?) ON CONFLICT(id) DO NOTHING', ligne)
                if db.execute('SELECT * FROM positions WHERE id=?', (ligne[0],)).fetchone() != ligne:
                    return self.repondre(409, {'erreur': 'Identifiant déjà utilisé'})
        except sqlite3.Error:
            return self.repondre(503, {'erreur': 'Stockage indisponible'})
        self.repondre(200, {'id': ligne[0]})


if __name__ == '__main__':
    args = argparse.ArgumentParser()
    args.add_argument('--lan', action='store_true', help='Accepter les iPhone du réseau local')
    args.add_argument('--port', type=int, default=8765)
    args.add_argument('--db', type=Path, default=Path(__file__).with_name('positions.sqlite3'))
    opt = args.parse_args()
    with sqlite3.connect(opt.db) as db:
        db.execute('CREATE TABLE IF NOT EXISTS positions (id TEXT PRIMARY KEY, mobile TEXT, instant TEXT, latitude REAL, longitude REAL, precision REAL, vitesse REAL, cap REAL)')
    serveur = ThreadingHTTPServer(('0.0.0.0' if opt.lan else '127.0.0.1', opt.port), Reception)
    serveur.base = opt.db
    print(f'Récepteur actif. Compteur sur http://localhost:{opt.port}/etat', flush=True)
    serveur.serve_forever()
