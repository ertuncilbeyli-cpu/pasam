// Paşam ikon seti: tek tip SVG (24×24, 2px yuvarlak çizgi). Renk `renk` ile, boyut `boyut` ile verilir.
// Emoji/sistem simgesi yerine her yerde bunlar kullanılır. Turuncu vurgu: IKON_TURUNCU.
import React from 'react';
import Svg, { Path, Circle, Rect, Line, Polyline } from 'react-native-svg';
import { T } from './tema';

export const IKON_TURUNCU = T.vurgu;

export type IkonAd =
  | 'hoparlor' | 'durdur' | 'gonder' | 'mikrofon' | 'arti' | 'kapat' | 'onay' | 'ayar'
  | 'belge' | 'resim' | 'video' | 'muzik' | 'atac' | 'oynat' | 'geri' | 'kalem' | 'cop'
  | 'sabit' | 'sohbet' | 'arac' | 'pano' | 'saat' | 'asagi' | 'sag' | 'sol' | 'yukari'
  | 'dallan' | 'robot' | 'sil' | 'enter' | 'tab' | 'kilit' | 'kilitacik' | 'kopya' | 'disli';

export function Ikon({ ad, boyut = 22, renk = T.metin, kalin = 2 }: { ad: IkonAd; boyut?: number; renk?: string; kalin?: number }) {
  const p = { stroke: renk, strokeWidth: kalin, strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const, fill: 'none' };
  let ic: React.ReactNode = null;
  switch (ad) {
    case 'hoparlor':
      ic = (<>
        <Path {...p} d="M4 9.5v5h3.5L12 18.5v-13L7.5 9.5H4z" />
        <Path {...p} d="M15.5 9a4 4 0 0 1 0 6" />
        <Path {...p} d="M18 6.5a7.5 7.5 0 0 1 0 11" />
      </>); break;
    case 'durdur':
      ic = <Rect x="6.5" y="6.5" width="11" height="11" rx="2.5" fill={renk} stroke={renk} strokeWidth={kalin} strokeLinejoin="round" />; break;
    case 'gonder':
      ic = (<><Line {...p} x1="12" y1="19" x2="12" y2="5" /><Polyline {...p} points="6 11 12 5 18 11" /></>); break;
    case 'mikrofon':
      ic = (<>
        <Rect {...p} x="9" y="3" width="6" height="11" rx="3" />
        <Path {...p} d="M5.5 11.5a6.5 6.5 0 0 0 13 0" />
        <Line {...p} x1="12" y1="18" x2="12" y2="21" />
      </>); break;
    case 'arti':
      ic = (<><Line {...p} x1="12" y1="5" x2="12" y2="19" /><Line {...p} x1="5" y1="12" x2="19" y2="12" /></>); break;
    case 'kapat':
      ic = (<><Line {...p} x1="6" y1="6" x2="18" y2="18" /><Line {...p} x1="18" y1="6" x2="6" y2="18" /></>); break;
    case 'kopya':
      ic = (<><Rect {...p} x="8.5" y="8.5" width="11" height="11" rx="2" /><Path {...p} d="M15.5 8.5V6a1.5 1.5 0 0 0-1.5-1.5H6A1.5 1.5 0 0 0 4.5 6v8A1.5 1.5 0 0 0 6 15.5h2.5" /></>); break;
    case 'onay':
      ic = <Polyline {...p} points="5 12.5 10 17.5 19 7" />; break;
    case 'disli': {
      const dis = [0, 45, 90, 135, 180, 225, 270, 315].map((a) => {
        const r = (a * Math.PI) / 180, c = Math.cos(r), s2 = Math.sin(r);
        return <Line key={a} {...p} x1={12 + 7.2 * c} y1={12 + 7.2 * s2} x2={12 + 9.6 * c} y2={12 + 9.6 * s2} />;
      });
      ic = (<><Circle {...p} cx="12" cy="12" r="6" /><Circle {...p} cx="12" cy="12" r="2.4" />{dis}</>); break;
    }
    case 'ayar':
      ic = (<>
        <Line {...p} x1="4" y1="7" x2="20" y2="7" />
        <Line {...p} x1="4" y1="17" x2="20" y2="17" />
        <Circle {...p} cx="9" cy="7" r="2.5" fill={T.yuzey} />
        <Circle {...p} cx="15" cy="17" r="2.5" fill={T.yuzey} />
      </>); break;
    case 'belge':
      ic = (<>
        <Path {...p} d="M7 3h7l5 5v11a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2z" />
        <Path {...p} d="M14 3v5h5" />
        <Line {...p} x1="8.5" y1="13" x2="15.5" y2="13" />
        <Line {...p} x1="8.5" y1="16.5" x2="13" y2="16.5" />
      </>); break;
    case 'resim':
      ic = (<>
        <Rect {...p} x="3.5" y="4.5" width="17" height="15" rx="3" />
        <Circle {...p} cx="9" cy="10" r="1.6" />
        <Path {...p} d="M4 17l5-4.5 3.5 3L15 13.5l5 4" />
      </>); break;
    case 'video':
      ic = (<>
        <Rect {...p} x="3" y="6" width="13" height="12" rx="3" />
        <Path {...p} d="M16 10.5l5-3v9l-5-3" />
      </>); break;
    case 'muzik':
      ic = (<>
        <Path {...p} d="M9 18V6l10-2v12" />
        <Circle {...p} cx="6.5" cy="18" r="2.5" />
        <Circle {...p} cx="16.5" cy="16" r="2.5" />
      </>); break;
    case 'atac':
      ic = <Path {...p} d="M19.5 11.5l-7.2 7.2a4.5 4.5 0 0 1-6.4-6.4l7.6-7.6a3 3 0 0 1 4.3 4.3l-7.6 7.6a1.5 1.5 0 0 1-2.1-2.1l6.9-6.9" />; break;
    case 'oynat':
      ic = <Path d="M8 5.5v13l11-6.5z" fill={renk} stroke={renk} strokeWidth={kalin} strokeLinejoin="round" />; break;
    case 'geri':
      ic = (<><Path {...p} d="M9 14L4 9l5-5" /><Path {...p} d="M4 9h10a6 6 0 0 1 0 12h-3" /></>); break;
    case 'kalem':
      ic = (<><Path {...p} d="M4 20l1-4L16.5 4.5a2.1 2.1 0 0 1 3 3L8 19l-4 1z" /><Line {...p} x1="14" y1="7" x2="17" y2="10" /></>); break;
    case 'cop':
      ic = (<>
        <Line {...p} x1="4" y1="7" x2="20" y2="7" />
        <Path {...p} d="M9 7V4.5h6V7" />
        <Path {...p} d="M6 7l1 12.5a1.5 1.5 0 0 0 1.5 1.5h7a1.5 1.5 0 0 0 1.5-1.5L18 7" />
        <Line {...p} x1="10" y1="11" x2="10" y2="17" />
        <Line {...p} x1="14" y1="11" x2="14" y2="17" />
      </>); break;
    case 'kilit':
      ic = (<><Rect {...p} x="5" y="11" width="14" height="9" rx="2.5" /><Path {...p} d="M8 11V8a4 4 0 0 1 8 0v3" /></>); break;
    case 'kilitacik':
      ic = (<><Rect {...p} x="5" y="11" width="14" height="9" rx="2.5" /><Path {...p} d="M8 11V8a4 4 0 0 1 7.5-1.9" /></>); break;
    case 'sabit':
      ic = (<><Path {...p} d="M9 3.5h6l-1 6 3 3.5H7l3-3.5-1-6z" /><Line {...p} x1="12" y1="13" x2="12" y2="21" /></>); break;
    case 'sohbet':
      ic = (<><Path {...p} d="M4 6.5A2.5 2.5 0 0 1 6.5 4h11A2.5 2.5 0 0 1 20 6.5v7a2.5 2.5 0 0 1-2.5 2.5H11l-4.5 4v-4h0A2.5 2.5 0 0 1 4 13.5v-7z" /></>); break;
    case 'arac':
      ic = <Path {...p} d="M14.5 6.5a4 4 0 0 0-5.3 5.2L3.8 17.1a1.8 1.8 0 0 0 2.5 2.5l5.4-5.4a4 4 0 0 0 5.2-5.3l-2.6 2.6-2.4-.5-.5-2.4 2.6-2.6z" />; break;
    case 'pano':
      ic = (<>
        <Rect {...p} x="5" y="5" width="14" height="16" rx="2.5" />
        <Rect {...p} x="9" y="3" width="6" height="4" rx="1.5" fill={T.yuzey} />
        <Line {...p} x1="9" y1="12" x2="15" y2="12" />
        <Line {...p} x1="9" y1="16" x2="13" y2="16" />
      </>); break;
    case 'saat':
      ic = (<><Circle {...p} cx="12" cy="12" r="8.5" /><Polyline {...p} points="12 7 12 12 15.5 14" /></>); break;
    case 'asagi': ic = <Polyline {...p} points="6 9.5 12 15.5 18 9.5" />; break;
    case 'yukari': ic = <Polyline {...p} points="6 14.5 12 8.5 18 14.5" />; break;
    case 'sag': ic = <Polyline {...p} points="9.5 6 15.5 12 9.5 18" />; break;
    case 'sol': ic = <Polyline {...p} points="14.5 6 8.5 12 14.5 18" />; break;
    case 'dallan':
      ic = (<><Path {...p} d="M6 4v8a3 3 0 0 0 3 3h9" /><Polyline {...p} points="14 11 18 15 14 19" /></>); break;
    case 'robot':
      ic = (<>
        <Line {...p} x1="12" y1="3" x2="12" y2="6" />
        <Circle cx="12" cy="3" r="1.2" fill={IKON_TURUNCU} stroke={IKON_TURUNCU} strokeWidth={1} />
        <Rect {...p} x="4" y="6" width="16" height="14" rx="5" />
        <Circle cx="9" cy="12" r="1.5" fill={IKON_TURUNCU} />
        <Circle cx="15" cy="12" r="1.5" fill={IKON_TURUNCU} />
        <Path {...p} d="M9.5 16.2c1.5 1 3.5 1 5 0" />
      </>); break;
    case 'sil':
      ic = (<>
        <Path {...p} d="M9 6h10a1.5 1.5 0 0 1 1.5 1.5v9A1.5 1.5 0 0 1 19 18H9l-5.5-6L9 6z" />
        <Line {...p} x1="12.5" y1="10" x2="16.5" y2="14" />
        <Line {...p} x1="16.5" y1="10" x2="12.5" y2="14" />
      </>); break;
    case 'enter':
      ic = (<><Path {...p} d="M19 5v6a2 2 0 0 1-2 2H5" /><Polyline {...p} points="9 9 5 13 9 17" /></>); break;
    case 'tab':
      ic = (<><Line {...p} x1="4" y1="12" x2="17" y2="12" /><Polyline {...p} points="13 8 17 12 13 16" /><Line {...p} x1="20" y1="6" x2="20" y2="18" /></>); break;
  }
  return <Svg width={boyut} height={boyut} viewBox="0 0 24 24">{ic}</Svg>;
}
