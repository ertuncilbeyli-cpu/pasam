// Paşam'ın kafası — Mac uygulamasındaki 3B robotun (uygulama/main.swift, Robot sınıfı) three.js kopyası.
// Aynı ölçüler, ışıklar, malzemeler, renkler ve davranış: durum rengi, LED ağız, kaşlar, göz kırpma,
// boşta kendi kendine jestler, dokununca irkilme, fareye bakma.
import * as THREE from 'three';
import { RoundedBoxGeometry } from 'three/addons/geometries/RoundedBoxGeometry.js';

// durumRengi (main.swift) ile aynı
export function durumRengi(durum) {
  switch (durum) {
    case 'dinliyor': return [0.25, 0.85, 1.0];
    case 'dusunuyor': case 'yaziya_ceviriyor': return [1.0, 0.78, 0.15];
    case 'konusuyor': return [1.0, 0.30, 0.12];
    case 'baglaniyor': return [0.55, 0.55, 0.55];
    default: return [1.0, 0.45, 0.12];
  }
}
export function durumRengiCss(durum) {
  const [r, g, b] = durumRengi(durum);
  return `rgb(${Math.round(r * 255)}, ${Math.round(g * 255)}, ${Math.round(b * 255)})`;
}

const rastgele = (a, b) => a + Math.random() * (b - a);

export class Robot {
  constructor(tuval) {
    this.renderer = new THREE.WebGLRenderer({ canvas: tuval, antialias: true, alpha: true });
    this.renderer.setPixelRatio(window.devicePixelRatio || 1);
    this.renderer.setClearColor(0x000000, 0);
    this.sahne = new THREE.Scene();
    this.kamera = new THREE.PerspectiveCamera(32, 1, 0.1, 100);
    this.kamera.position.set(0, 0.2, 5.2);

    // SceneKit ışık gücü 1000 = 1.0; three'nin fiziksel ışık birimi için π ile çarpılır
    const P = Math.PI;
    const isik = (renk, guc, x, y, z) => {
      const l = new THREE.PointLight(renk, guc * P, 0, 0); l.position.set(x, y, z); this.sahne.add(l);
    };
    isik(0xffffff, 0.9, 2.5, 3, 4);
    isik(new THREE.Color().setRGB(0.4, 0.6, 1, THREE.SRGBColorSpace), 0.5, -3, 1, -1.5);
    this.sahne.add(new THREE.AmbientLight(0xffffff, 0.26 * P));

    const metal = new THREE.MeshPhongMaterial({
      color: new THREE.Color().setRGB(0.27, 0.29, 0.33, THREE.SRGBColorSpace),
      specular: new THREE.Color().setRGB(0.95, 0.95, 0.95, THREE.SRGBColorSpace), shininess: 40,
    });
    const siyah = new THREE.MeshPhongMaterial({
      color: new THREE.Color().setRGB(0.03, 0.03, 0.03, THREE.SRGBColorSpace),
      specular: new THREE.Color().setRGB(0.6, 0.6, 0.6, THREE.SRGBColorSpace), shininess: 90,
    });
    this.isiklar = [];
    const parlak = () => { const m = new THREE.MeshBasicMaterial({ color: 0xff7320 }); this.isiklar.push(m); return m; };

    this.kafa = new THREE.Group();
    this.sahne.add(this.kafa);
    const kutu = (w, h, l, r, m, x, y, z) => {
      const yaricap = Math.min(r, w / 2, h / 2, l / 2);
      const n = new THREE.Mesh(new RoundedBoxGeometry(w, h, l, 4, yaricap), m);
      n.position.set(x, y, z); this.kafa.add(n); return n;
    };
    kutu(1.7, 1.35, 1.3, 0.32, metal, 0, 0, 0);            // kafa
    kutu(1.38, 0.98, 0.08, 0.22, siyah, 0, -0.02, 0.62);   // yüz camı
    kutu(0.9, 0.08, 0.9, 0.04, metal, 0, 0.7, 0);          // tepe plakası
    this.gozler = []; this.gozYeri = [];
    for (const x of [-0.32, 0.32]) {                        // gözler
      this.gozler.push(kutu(0.34, 0.2, 0.03, 0.09, parlak(), x, 0.08, 0.68)); this.gozYeri.push([x, 0.08, 0.68]);
    }
    this.kaslar = [-0.32, 0.32].map((x) => kutu(0.4, 0.07, 0.03, 0.03, parlak(), x, 0.34, 0.68));   // kaşlar
    this.agiz = [];
    for (let i = 0; i < 7; i++) this.agiz.push(kutu(0.075, 0.055, 0.03, 0.02, parlak(), (i - 3) * 0.1, -0.3, 0.68));
    for (const x of [-0.88, 0.88]) {                        // kulaklar
      const n = new THREE.Mesh(new THREE.CylinderGeometry(0.22, 0.22, 0.14, 40), metal);
      n.rotation.z = Math.PI / 2; n.position.set(x, 0, 0); this.kafa.add(n);
      const h = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.1, 0.16, 32), parlak());
      h.rotation.z = Math.PI / 2; h.position.set(x * 1.02, 0, 0); this.kafa.add(h);
    }
    const cubuk = new THREE.Mesh(new THREE.CylinderGeometry(0.03, 0.03, 0.38, 16), metal);
    cubuk.position.set(0, 0.9, 0); this.kafa.add(cubuk);
    this.antenTopu = new THREE.Mesh(new THREE.SphereGeometry(0.085, 24, 16), parlak());
    this.antenTopu.position.set(0, 1.1, 0); this.kafa.add(this.antenTopu);

    this.yumusak = 0; this.kirpmaBas = -10; this.sonrakiKirpma = 2;
    this.jest = 0; this.jestBas = -10; this.sonrakiJest = 3;
    this.kafaAci = [0, 0, 0]; this.sonKareT = 0; this.irkilme = -10;
  }

  boyutla(en, boy) {
    this.renderer.setSize(en, boy, false);
    this.kamera.aspect = en / boy; this.kamera.updateProjectionMatrix();
  }

  irk(t) { this.irkilme = t; }

  /** bakis: fareye doğru normalize yön {x, y} (-1…1) ya da null */
  guncelle(durum, seviye, t, bakis = null) {
    const [r, g, b] = durumRengi(durum);
    for (const m of this.isiklar) m.color.setRGB(r, g, b, THREE.SRGBColorSpace);
    this.yumusak += (seviye - this.yumusak) * 0.35;
    const s = this.yumusak;

    let rx = 0, ry = 0, rz = 0, kasAci = 0.38, kasY = 0, gozO = 1, gozX = 0, gozY = 0, anten = 1, esneme = 0;
    const bx = bakis ? bakis.x : 0, by = bakis ? bakis.y : 0;
    switch (durum) {
      case 'dinliyor':
        rz = 0.13 + Math.sin(t * 1.5) * 0.03; rx = -0.06 - by * 0.2; ry = bx * 0.3;
        kasAci = 0.12; kasY = 0.07; gozO = 1.05 + s * 0.6; break;
      case 'dusunuyor': case 'yaziya_ceviriyor':
        ry = Math.sin(t * 1.3) * 0.32; rx = -0.2 + Math.sin(t * 0.9) * 0.05; gozX = Math.sin(t * 2.2) * 0.06; gozY = 0.06;
        kasAci = 0.25 + Math.sin(t * 3) * 0.12; anten = 1 + 0.35 * Math.abs(Math.sin(t * 5)); break;
      case 'konusuyor':
        ry = Math.sin(t * 0.8) * 0.13 + bx * 0.3; rx = s * 0.14 - 0.03 - by * 0.2; kasAci = 0.42 + s * 0.22; kasY = -s * 0.03;
        gozX = bx * 0.05; break;
      case 'baglaniyor':
        rx = 0.28; ry = Math.sin(t * 0.5) * 0.1; gozO = 0.35; kasAci = 0.05; break;
      default:
        if (bakis) {
          ry = bx * 0.6; rx = -by * 0.45; gozX = bx * 0.08; gozY = by * 0.06; kasAci = 0.42 + 0.06 * Math.sin(t * 2);
        } else {
          ry = Math.sin(t * 0.6) * 0.2; rx = Math.sin(t * 0.45) * 0.05;
          if (t > this.sonrakiJest) { this.jest = Math.floor(Math.random() * 8); this.jestBas = t; this.sonrakiJest = t + rastgele(2.2, 4.2); }
          const jt = t - this.jestBas;
          const e = jt < 1.8 ? Math.sin(Math.min(jt / 1.8, 1) * Math.PI) : 0;
          switch (this.jest) {
            case 0: ry += e * 0.7 * Math.sin(jt * 2.6); break;                                    // etrafa bakınma
            case 1: gozY += e * 0.1; gozX += e * 0.08 * Math.cos(jt * 5); rx -= e * 0.15; break;  // göz devirme
            case 2: gozO *= 1 - 0.55 * e; kasAci += 0.3 * e; break;                               // kısık, sinirli bakış
            case 3: rx -= 0.4 * e; esneme = e; gozO *= 1 - 0.7 * e; break;                        // esneme
            case 4: rx += 0.3 * e; ry += 0.2 * e; break;                                          // iç çekme
            case 5: anten = 1 + 0.7 * e * Math.abs(Math.sin(jt * 14)); break;                     // anten seğirmesi
            case 6: { const yon = Math.cos(Math.min(jt / 1.8, 1) * Math.PI); ry += e * 0.7 * yon; gozX += e * 0.09 * yon; break; }
            default: rz = e * 0.14 * Math.sin(jt * 4.5); kasY = 0.05 * e;                         // söylenme
          }
        }
    }
    const dt = Math.min(Math.max(t - this.sonKareT, 0), 0.1); this.sonKareT = t;
    const a = 1 - Math.exp(-dt * 11);
    const k = this.kafaAci;
    k[0] += (rx - k[0]) * a; k[1] += (ry - k[1]) * a; k[2] += (rz - k[2]) * a;
    let irX = 0, irZ = 0;
    const ir = t - this.irkilme;
    if (ir >= 0 && ir < 0.8) {
      const e = 1 - ir / 0.8;
      irZ = Math.sin(ir * 38) * 0.28 * e; irX = -0.22 * e; gozO *= 1 - 0.55 * e; kasAci += 0.35 * e; anten += 0.8 * e;
    }
    this.kafa.rotation.set(k[0] + irX, k[1], k[2] + irZ);

    if (t > this.sonrakiKirpma) { this.kirpmaBas = t; this.sonrakiKirpma = t + rastgele(2.5, 5.5); }
    const kirp = t - this.kirpmaBas < 0.14 && durum !== 'baglaniyor' ? 0.1 : 1;
    this.gozler.forEach((g, i) => {
      const p = this.gozYeri[i];
      g.position.set(p[0] + gozX, p[1] + gozY, p[2]);
      g.scale.set(gozO, Math.max(0.08, gozO * kirp), 1);
    });
    this.kaslar[0].rotation.z = -kasAci; this.kaslar[1].rotation.z = kasAci;
    for (const k2 of this.kaslar) k2.position.y = 0.34 + kasY;

    const agirlik = [0.45, 0.75, 1, 1, 1, 0.75, 0.45];
    this.agiz.forEach((b2, i) => {
      const w = agirlik[i];
      let h = 1;
      if (durum === 'konusuyor') h = 1 + s * 7 * w * (0.65 + 0.35 * Math.sin(t * 19 + i * 1.7));
      else if (durum === 'dinliyor') h = 1 + s * 3 * w;
      else if (durum === 'dusunuyor' || durum === 'yaziya_ceviriyor') h = 1 + 1.2 * Math.max(0, Math.sin(t * 6 - i * 0.9));
      else h = 1 + esneme * 6 * w + s * 7 * w * (0.65 + 0.35 * Math.sin(t * 19 + i * 1.7));
      b2.scale.set(1, h, 1);
      const kavis = durum === 'konusuyor' || s > 0.05 ? 0 : -0.018 * Math.abs(i - 3);   // boşta asık surat
      b2.position.y = -0.3 + kavis;
    });
    this.antenTopu.scale.setScalar(anten);
    this.renderer.render(this.sahne, this.kamera);
  }
}
