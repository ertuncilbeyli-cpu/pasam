// Paşam'ın kafası — Mac'teki 3B robotun (uygulama/main.swift, Robot sınıfı) BİREBİR aynısı.
// Çizim yerelde: ios/Pasam/PasamKafa.swift aynı SceneKit sahnesini (geometri, ışıklar, malzemeler,
// ifadeler, boşta jestler, irkilme) kuruyor. Burası yalnızca durum/ses seviyesini ve dokunmayı iletir.
// Sohbet ekranı ve ana menü aynı bileşeni kullanır.
import { useEffect, useState } from 'react';
import { NativeModules, Pressable, requireNativeComponent, View, type ViewProps } from 'react-native';

type YerelProps = ViewProps & { durum: string; caliyor: boolean; dokunma: number };
const YerelKafa = requireNativeComponent<YerelProps>('PasamKafa');
const yonetici = NativeModules.PasamKafaManager as { seviye?: (s: number) => void } | undefined;

// Ses seviyesi tüm kafalar için ortak; her karede prop göndermek yerine doğrudan yerel tarafa yazılır.
let sonGonderilen = -1;
function seviyeGonder(s: number) {
  if (Math.abs(s - sonGonderilen) < 0.004) return;
  sonGonderilen = s;
  yonetici?.seviye?.(s);
}

// seviye: Mac'ten gelen ses seviyesi (ref: her karede okunur, ekranı yeniden çizdirmez).
// caliyor: ses telefonda çalıyor (seviye gelmez) → ağız kendi oynar.
type Props = { durum: string; seviye: { current: number }; caliyor: boolean; boy: number; onDokun?: () => void };

export default function Kafa({ durum, seviye, caliyor, boy, onDokun }: Props) {
  const [dokunma, setDokunma] = useState(0);

  useEffect(() => {
    let id = 0;
    const dongu = () => { seviyeGonder(seviye.current); id = requestAnimationFrame(dongu); };
    id = requestAnimationFrame(dongu);
    return () => cancelAnimationFrame(id);
  }, [seviye]);

  const boyut = { width: boy * (160 / 140), height: boy };
  return (
    <Pressable onPress={() => { setDokunma((n) => n + 1); onDokun?.(); }} hitSlop={6}>
      <View style={boyut} pointerEvents="none">
        <YerelKafa style={boyut} durum={durum} caliyor={caliyor} dokunma={dokunma} />
      </View>
    </Pressable>
  );
}
