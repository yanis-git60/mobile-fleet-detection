// Coordonnées métriques locales autour de Compiègne.
function metres(point) {
  return [(point[1]-2.82)*72350,(point[0]-49.42)*111200];
}
function distance(a,b) { return Math.hypot(a[0]-b[0],a[1]-b[1]); }

function lireAcquisition(csv) {
  const lignes=csv.trim().split(/\r?\n/);
  const frames=new Map();
  for (const ligne of lignes.slice(1)) {
    const [id,date,lat,lon]=ligne.split(',');
    const t=Date.parse(date);
    if (!frames.has(t)) frames.set(t,{t,points:{}});
    frames.get(t).points[id]=metres([Number(lat),Number(lon)]);
  }
  return [...frames.values()].sort((a,b)=>a.t-b.t);
}

function compatibles(id,autre,frames,k) {
  // Fenêtre de 12 secondes, 7 acquisitions à deux secondes d'intervalle.
  const debut=k-6, fin=frames[k].points, start=frames[debut].points;
  for (let i=debut;i<=k;i++) {
    const a=frames[i].points[id], b=frames[i].points[autre];
    if (!a || !b || distance(a,b)>22) return false;
  }
  const duree=(frames[k].t-frames[debut].t)/1000;
  if (duree<=0 || duree>15) return false;
  const vitesseA=distance(fin[id],start[id])/duree;
  const vitesseB=distance(fin[autre],start[autre])/duree;
  if (Math.abs(vitesseA-vitesseB)>2 || Math.min(vitesseA,vitesseB)<1) return false;
  const cap=i=>Math.atan2(fin[i][1]-start[i][1],fin[i][0]-start[i][0]);
  return Math.cos(cap(id)-cap(autre))>=Math.cos(25*Math.PI/180);
}

function meilleurGroupe(ids,compatible) {
  let meilleur=[];
  function visiter(groupe,suite) {
    if (groupe.length>meilleur.length) meilleur=groupe;
    suite.forEach((id,j)=>{
      if (groupe.every(a=>compatible(a,id))) visiter([...groupe,id],suite.slice(j+1));
    });
  }
  visiter([],ids);
  return meilleur.length>=3 ? meilleur : [];
}

function distanceTrace(p,trace) {
  let min=Infinity;
  for (let i=1;i<trace.length;i++) {
    const a=trace[i-1], b=trace[i], dx=b[0]-a[0], dy=b[1]-a[1];
    const frac=Math.max(0,Math.min(1,((p[0]-a[0])*dx+(p[1]-a[1])*dy)/(dx*dx+dy*dy || 1)));
    min=Math.min(min,(a[0]+frac*dx-p[0])**2+(a[1]+frac*dy-p[1])**2);
  }
  return Math.sqrt(min);
}

function analyser(frames,routes) {
  const variantes=Object.entries(routes).flatMap(([ligne,traces])=>
    traces.map(trace=>({ligne,trace:trace.map(metres),somme:0})));
  let membres=[],derniereConfirmation=-Infinity,n=0,ligne=null,dernierPoint=null;
  return frames.map((f,k)=>{
    const ids=Object.keys(f.points).sort();
    const groupe=k<6 ? [] : meilleurGroupe(ids,(a,b)=>compatibles(a,b,frames,k));
    if (groupe.length) {
      if (!groupe.some(id=>membres.includes(id))) {
        n=0; ligne=null; dernierPoint=null; variantes.forEach(v=>v.somme=0);
      }
      membres=groupe;
      derniereConfirmation=f.t;
    } else {
      const proche=membres.every(a=>f.points[a] &&
        membres.every(b=>f.points[b] && distance(f.points[a],f.points[b])<=22));
      if (!proche || f.t-derniereConfirmation>20000) { membres=[]; ligne=null; }
    }
    if (membres.length) {
      const centre=[0,1].map(j=>membres.reduce((s,id)=>s+f.points[id][j],0)/membres.length);
      if (!dernierPoint || distance(centre,dernierPoint)>=65) {
        dernierPoint=centre;
        n++;
        const scores={};
        for (const v of variantes) {
          v.somme+=distanceTrace(centre,v.trace);
          scores[v.ligne]=Math.min(scores[v.ligne]??Infinity,v.somme/n);
        }
        const classement=Object.entries(scores).sort((a,b)=>a[1]-b[1]);
        const [premier,second]=classement;
        ligne=n>=4 && premier && second && premier[1]<=35 && second[1]-premier[1]>=15 ? premier[0] : null;
      }
    }
    return {membres:[...membres],ligne};
  });
}
if (typeof module!=='undefined') module.exports={analyser,lireAcquisition,metres};

// Projection d'une observation sur le tracé orienté Gare → Hôpital.
function preparerAttente(frames,reseau) {
  const trace=reseau.trace.map(metres), cumul=[0];
  for(let i=1;i<trace.length;i++) cumul.push(cumul[i-1]+distance(trace[i-1],trace[i]));
  function abscisse(pt) {
    let best=Infinity, abs=0;
    for(let i=1;i<trace.length;i++){
      const a=trace[i-1],b=trace[i],dx=b[0]-a[0],dy=b[1]-a[1],l=cumul[i]-cumul[i-1];
      if(!l) continue;
      const t=Math.max(0,Math.min(1,((pt[0]-a[0])*dx+(pt[1]-a[1])*dy)/(l*l)));
      const d=(pt[0]-a[0]-dx*t)**2+(pt[1]-a[1]-dy*t)**2;
      if(d<best){best=d;abs=cumul[i-1]+t*l;}
    }
    return abs;
  }
  const arrets=reseau.stops.map(s=>abscisse(metres(s.point)));
  const suivi=analyser(frames,reseau.routes);
  let progress=0,vitesse=8;
  const bus=frames.map((f,k)=>{
    const g=suivi[k];
    if(!g.membres.length) return null;
    const point=[0,1].map(j=>g.membres.reduce((sum,id)=>sum+f.points[id][j],0)/g.membres.length);
    const pos=Math.max(progress,abscisse(point));
    const dt=k ? (f.t-frames[k-1].t)/1000:0;
    const v=dt>0?(pos-progress)/dt:0;
    if(v>2 && v<15) vitesse=vitesse*.8+v*.2;
    progress=pos;
    return {pos,point,vitesse,ligne:g.ligne};
  });
  return {arrets,bus};
}

function prochainPassage(suivi,indice,secondes) {
  // La démonstration lance un véhicule toutes les 6 minutes.
  const intervalle=360,phase=((Math.floor(secondes)%intervalle)+intervalle)%intervalle;
  const cible=suivi.arrets[indice];
  let candidats=[];
  for(let age=phase;age<=2*(suivi.bus.length-1);age+=intervalle){
    const mesure=suivi.bus[Math.floor(age/2)];
    if(!mesure || mesure.ligne!=='5') continue;
    const reste=cible-mesure.pos;
    if(reste < -18) continue;
    const intermediaires=suivi.arrets.slice(0,indice).filter(s=>s>mesure.pos+18).length;
    const attente=reste<=18?0:Math.round(reste/mesure.vitesse+8*intermediaires);
    candidats.push({attente,source:'gps',point:mesure.point});
  }
  if(indice===0 && phase<=8) return {attente:0,source:'depart',point:null};
  // Quand aucun véhicule identifié n’approche, prévoir le premier départ simulé disponible.
  if(!candidats.length){
    const courant=suivi.bus[Math.floor(phase/2)];
    const enDebut=(!courant || courant.ligne!=='5') && phase<=cible/8+indice*8;
    const avantDepart=enDebut?-phase:intervalle-phase;
    return {attente:Math.max(0,Math.round(avantDepart+cible/8+indice*8)),source:'depart',point:null};
  }
  return candidats.reduce((a,b)=>a.attente<=b.attente?a:b);
}
