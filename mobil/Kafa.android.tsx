// Paşam'ın kafası — ANDROID sürümü (iOS'ta Kafa.tsx yerel SceneKit kafasını kullanır; Metro Android'de bu dosyayı seçer).
// Mac'teki 3B robot kafasının (uygulama/main.swift, Robot sınıfı) SVG uyarlaması: aynı ölçüler, renkler ve davranış
// (durum rengi, LED ağız, kaşlar, göz kırpma, boşta jestler, dokununca irkilme). 3B dönüş basit yansıtmayla taklit edilir.
import { useEffect, useRef, useState } from 'react';
import { Pressable } from 'react-native';
import Svg, { Circle, Defs, Ellipse, G, Line, LinearGradient, Rect, Stop } from 'react-native-svg';

const RENK: Record<string, string> = {
  dinliyor: '#40d9ff', dusunuyor: '#ffc726', yaziya_ceviriyor: '#ffc726', konusuyor: '#ff4d1f',
  baglaniyor: '#8c8c8c',
};
const VARSAYILAN = '#ff7320';

// seviye: Mac'ten gelen ses seviyesi (ref: her karede okunur, ekranı yeniden çizdirmez).
// caliyor: ses telefonda çalıyor (seviye gelmez) → ağız kendi oynar.
type Props = { durum: string; seviye: { current: number }; caliyor: boolean; boy: number; onDokun?: () => void };

export default function Kafa({ durum, seviye, caliyor, boy, onDokun }: Props) {
  const [, setKare] = useState(0);
  const d = useRef({
    t0: Date.now() / 1000, yumusak: 0, aci: [0, 0, 0], sonT: 0, irkilme: -10,
    kirpBas: -10, sonrakiKirp: 2, jest: 0, jestBas: -10, sonrakiJest: 3,
  }).current;
  const disaridan = useRef({ durum, caliyor });
  disaridan.current = { durum, caliyor };

  useEffect(() => {
    let id = 0, son = 0;
    const dongu = (ms: number) => {
      if (ms - son > 30) { son = ms; setKare((k) => (k + 1) % 1e6); }
      id = requestAnimationFrame(dongu);
    };
    id = requestAnimationFrame(dongu);
    return () => cancelAnimationFrame(id);
  }, []);

  const t = Date.now() / 1000 - d.t0;
  const dr = disaridan.current.durum;
  const durumK = disaridan.current.caliyor ? 'konusuyor' : dr === 'kopuk' ? 'baglaniyor' : dr;
  const renk = RENK[durumK] ?? VARSAYILAN;
  const hedefSeviye = disaridan.current.caliyor
    ? 0.25 + 0.55 * Math.abs(Math.sin(t * 7.3) * Math.sin(t * 3.1 + 1))
    : seviye.current;
  d.yumusak += (hedefSeviye - d.yumusak) * 0.35;
  const s = d.yumusak;

  let rx = 0, ry = 0, rz = 0, kasAci = 0.38, kasY = 0, gozO = 1, gozX = 0, gozY = 0, anten = 1, esneme = 0;
  switch (durumK) {
    case 'dinliyor':
      rz = 0.13 + Math.sin(t * 1.5) * 0.03; rx = -0.06; kasAci = 0.12; kasY = 0.07; gozO = 1.05 + s * 0.6; break;
    case 'dusunuyor': case 'yaziya_ceviriyor':
      ry = Math.sin(t * 1.3) * 0.32; rx = -0.2 + Math.sin(t * 0.9) * 0.05; gozX = Math.sin(t * 2.2) * 0.06; gozY = 0.06;
      kasAci = 0.25 + Math.sin(t * 3) * 0.12; anten = 1 + 0.35 * Math.abs(Math.sin(t * 5)); break;
    case 'konusuyor':
      ry = Math.sin(t * 0.8) * 0.13; rx = s * 0.14 - 0.03; kasAci = 0.42 + s * 0.22; kasY = -s * 0.03; break;
    case 'baglaniyor':
      rx = 0.28; ry = Math.sin(t * 0.5) * 0.1; gozO = 0.35; kasAci = 0.05; break;
    default: {
      ry = Math.sin(t * 0.6) * 0.2; rx = Math.sin(t * 0.45) * 0.05;
      if (t > d.sonrakiJest) { d.jest = Math.floor(Math.random() * 8); d.jestBas = t; d.sonrakiJest = t + 2.2 + Math.random() * 2; }
      const jt = t - d.jestBas;
      const e = jt < 1.8 ? Math.sin(Math.min(jt / 1.8, 1) * Math.PI) : 0;
      switch (d.jest) {
        case 0: ry += e * 0.7 * Math.sin(jt * 2.6); break;                                   // etrafa bakınma
        case 1: gozY += e * 0.1; gozX += e * 0.08 * Math.cos(jt * 5); rx -= e * 0.15; break; // göz devirme
        case 2: gozO *= 1 - 0.55 * e; kasAci += 0.3 * e; break;                              // kısık, sinirli bakış
        case 3: rx -= 0.4 * e; esneme = e; gozO *= 1 - 0.7 * e; break;                       // esneme
        case 4: rx += 0.3 * e; ry += 0.2 * e; break;                                         // iç çekme
        case 5: anten = 1 + 0.7 * e * Math.abs(Math.sin(jt * 14)); break;                    // anten seğirmesi
        case 6: { const y = Math.cos(Math.min(jt / 1.8, 1) * Math.PI); ry += e * 0.7 * y; gozX += e * 0.09 * y; break; }
        default: rz = e * 0.14 * Math.sin(jt * 4.5); kasY = 0.05 * e;                        // söylenme
      }
    }
  }
  const dt = Math.min(Math.max(t - d.sonT, 0), 0.1); d.sonT = t;
  const a = 1 - Math.exp(-dt * 11);
  d.aci = [d.aci[0] + (rx - d.aci[0]) * a, d.aci[1] + (ry - d.aci[1]) * a, d.aci[2] + (rz - d.aci[2]) * a];
  let irX = 0, irZ = 0;
  const ir = t - d.irkilme;
  if (ir >= 0 && ir < 0.8) {
    const e = 1 - ir / 0.8;
    irZ = Math.sin(ir * 38) * 0.28 * e; irX = -0.22 * e; gozO *= 1 - 0.55 * e; kasAci += 0.35 * e; anten += 0.8 * e;
  }
  const RX = d.aci[0] + irX, RY = d.aci[1], RZ = d.aci[2] + irZ;
  if (t > d.sonrakiKirp) { d.kirpBas = t; d.sonrakiKirp = t + 2.5 + Math.random() * 3; }
  const kirp = t - d.kirpBas < 0.14 && durumK !== 'baglaniyor' ? 0.1 : 1;

  // basit 3B → 2B yansıtma (birim: sahne birimi; U piksel)
  const U = 52, CX = 80, CY = 74 + Math.sin(t * 1.3) * 2.5;   // havada hafifçe süzülür
  const cy = Math.cos(RY), sy = Math.sin(RY), cx = Math.cos(RX), sx = Math.sin(RX);
  const P = (x: number, y: number, z: number) => {
    const x1 = x * cy + z * sy, z1 = -x * sy + z * cy;
    const y2 = y * cx - z1 * sx;
    return [CX + x1 * U, CY - y2 * U] as const;
  };
  const onRect = (x: number, y: number, z: number, w: number, h: number, r: number, fill: string, op = 1, aci = 0) => {
    const [px, py] = P(x, y, z);
    const W = w * U * Math.abs(cy), H = h * U * Math.abs(cx);
    return { px, py, W, H, el: (key: string) => (
      <Rect key={key} x={px - W / 2} y={py - H / 2} width={W} height={H} rx={Math.min(r * U, W / 2, H / 2)}
        fill={fill} opacity={op} transform={aci ? `rotate(${aci} ${px} ${py})` : undefined} />
    ) };
  };

  // kafa gövdesi (kutu: 1.7 × 1.35 × 1.3)
  const govdeW = (1.7 * Math.abs(cy) + 1.3 * Math.abs(sy)) * U;
  const govdeH = (1.35 * Math.abs(cx) + 1.3 * Math.abs(sx)) * U;
  const [gx, gy] = P(0, 0, 0);
  const agirlik = [0.45, 0.75, 1, 1, 1, 0.75, 0.45];
  const ses = durumK === 'konusuyor' || s > 0.02;

  const kulak = (x: number) => {
    const [kx, ky] = P(x, 0, 0);
    const gor = x * sy < 0.3 ? 1 : 0.4;          // arkaya dönen kulak sönük
    return (
      <G key={`k${x}`} opacity={gor}>
        <Ellipse cx={kx} cy={ky} rx={0.07 * U + 0.15 * U * Math.abs(sy)} ry={0.22 * U} fill="#3a3e46" />
        <Ellipse cx={kx + (x > 0 ? 2 : -2)} cy={ky} rx={0.05 * U + 0.07 * U * Math.abs(sy)} ry={0.1 * U} fill={renk} />
      </G>
    );
  };
  const kulaklar = sy > 0 ? [kulak(-0.88), kulak(0.88)] : [kulak(0.88), kulak(-0.88)];

  const [a0x, a0y] = P(0, 0.71, 0), [a1x, a1y] = P(0, 1.08, 0), [tx, ty] = P(0, 1.1, 0);

  return (
    <Pressable onPress={() => { d.irkilme = Date.now() / 1000 - d.t0; onDokun?.(); }} hitSlop={6}>
      <Svg width={boy * (160 / 140)} height={boy} viewBox="0 0 160 140">
        <Defs>
          <LinearGradient id="metal" x1="0" y1="0" x2="0.35" y2="1">
            <Stop offset="0" stopColor="#5b616c" />
            <Stop offset="0.45" stopColor="#40444c" />
            <Stop offset="1" stopColor="#24262b" />
          </LinearGradient>
          <LinearGradient id="cam" x1="0" y1="0" x2="0" y2="1">
            <Stop offset="0" stopColor="#15161a" />
            <Stop offset="1" stopColor="#040405" />
          </LinearGradient>
        </Defs>
        <G transform={`rotate(${(-RZ * 180) / Math.PI} ${CX} ${CY})`}>
          {kulaklar[0]}
          <Line x1={a0x} y1={a0y} x2={a1x} y2={a1y} stroke="#4a4f58" strokeWidth={0.06 * U} strokeLinecap="round" />
          <Circle cx={tx} cy={ty} r={0.13 * U * anten} fill={renk} opacity={0.25} />
          <Circle cx={tx} cy={ty} r={0.085 * U * anten} fill={renk} />
          <Rect x={gx - govdeW / 2} y={gy - govdeH / 2} width={govdeW} height={govdeH} rx={0.32 * U} fill="url(#metal)" />
          <Rect x={gx - govdeW / 2 + 3} y={gy - govdeH / 2 + 2} width={govdeW - 6} height={4} rx={2} fill="#fff" opacity={0.08} />
          {onRect(0, 0.69, 0.2, 0.9, 0.06, 0.03, '#565b65').el('tepe')}
          {onRect(0, -0.02, 0.62, 1.38, 0.98, 0.22, 'url(#cam)').el('cam')}
          {[-0.32, 0.32].map((x, i) => {
            const W = 0.34 * gozO, H = 0.2 * Math.max(0.08, gozO * kirp);
            return (
              <G key={`g${i}`}>
                {onRect(x + gozX, 0.08 + gozY, 0.68, W + 0.1, H + 0.1, 0.12, renk, 0.22).el('p')}
                {onRect(x + gozX, 0.08 + gozY, 0.68, W, H, 0.09, renk).el('o')}
              </G>
            );
          })}
          {[-0.32, 0.32].map((x, i) =>
            onRect(x, 0.34 + kasY, 0.68, 0.4, 0.07, 0.03, renk, 1, ((i === 0 ? 1 : -1) * kasAci * 180) / Math.PI).el(`b${i}`))}
          {agirlik.map((w, i) => {
            let h = 1;
            if (durumK === 'konusuyor') h = 1 + s * 7 * w * (0.65 + 0.35 * Math.sin(t * 19 + i * 1.7));
            else if (durumK === 'dinliyor') h = 1 + s * 3 * w;
            else if (durumK === 'dusunuyor' || durumK === 'yaziya_ceviriyor') h = 1 + 1.2 * Math.max(0, Math.sin(t * 6 - i * 0.9));
            else h = 1 + esneme * 6 * w + s * 7 * w * (0.65 + 0.35 * Math.sin(t * 19 + i * 1.7));
            const kavis = ses ? 0 : -0.018 * Math.abs(i - 3);   // boşta asık surat
            return onRect((i - 3) * 0.1, -0.3 + kavis, 0.68, 0.075, 0.055 * h, 0.02, renk).el(`a${i}`);
          })}
          {kulaklar[1]}
        </G>
      </Svg>
    </Pressable>
  );
}
