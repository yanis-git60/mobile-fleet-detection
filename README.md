# Bus à Compiègne

Ouvre DetectionFlotte.xcodeproj sur le Mac, sélectionne un iPhone dans Xcode et lance avec ⌘R. L’écran d’accueil propose deux modes.

## J’attends le bus

Choisis un des 19 arrêts de la ligne TIC 5 vers Hôpital. L’écran place le voyageur à cet arrêt et indique automatiquement le temps restant avant le prochain passage simulé. Le point vert indique le bus détecté et le cercle orange l’arrêt choisi. La démo fonctionne hors ligne avec l’app ouverte. Le temps avance cinq fois plus vite.

Le scénario rejoue plusieurs départs espacés de six minutes, avec les six traces simulées de Demo/acquisition.csv décalées dans le temps. Pour chaque départ, le détecteur compare les téléphones par position, vitesse et cap. Il identifie la ligne parmi les lignes 1 à 6. Le centre du groupe est projeté sur le parcours. L’estimation utilise la distance restante, la vitesse en mouvement lissée et huit secondes par arrêt intermédiaire. Quand aucun bus identifié n’approche, la mention « Prévision à partir des départs simulés » indique que la fréquence fictive sert au calcul. Ces temps concernent la démonstration.

## Je suis dans le bus

**Sur simulateur.** Ouvre le dossier Serveur et double-clique sur Demarrer.command. Laisse la fenêtre Terminal ouverte. Autre possibilité depuis ce dossier : `python3 serveur.py` (Python 3 requis, aucune dépendance à installer). Dans l’app, garde http://localhost:8765, démarre l’envoi et accepte. Dans Xcode, choisis Debug → Simulate Location → TrajetDemo pour injecter des mesures. Le compteur « Confirmées par le serveur » augmente à chaque accusé de réception.

**Sur un vrai iPhone.** Connecte l’iPhone et le Mac au même Wi-Fi. Dans Terminal, ouvre le dossier Serveur et lance `python3 serveur.py --lan`. Sur le Mac, `scutil --get LocalHostName` indique le nom à utiliser. Par exemple, pour Mac-de-Yanis, saisis http://Mac-de-Yanis.local:8765 dans l’app. Autorise l’accès au réseau local et à la position si iOS le demande. Accepte les connexions entrantes sur le Mac si le pare-feu le demande. Ce petit récepteur HTTP est prévu pour une démonstration sur un réseau local de confiance.

Chaque mesure est envoyée au serveur choisi et enregistrée localement. Une coupure laisse les mesures dans la file de ce serveur. Les tentatives reprennent pendant la session et après un nouveau démarrage vers le même serveur. « Arrêter » ou revenir à l’accueil termine la session. Garde l’application ouverte pendant le trajet. Le mode attente se base sur les données simulées, indépendamment de ce flux passager.

Le serveur conserve les mesures dans Serveur/positions.sqlite3. Sur le Mac, ouvre http://localhost:8765/etat pour voir les nombres de mesures et de mobiles reçus. Une retransmission du même point compte une seule fois.

## Données

Tracés et arrêts théoriques du réseau TIC urbain, Agglomération de la région de Compiègne et Oise Mobilité, novembre 2026, Licence Ouverte 2.0. Ligne 5, course 25001, sens Gare-Jeanne d’Arc → Hôpital. [Ressource GTFS](https://transport.data.gouv.fr/resources/81066).
