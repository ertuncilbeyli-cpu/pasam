// Paşam'ın "Açık kağıt" temalı pencereleri: iOS'un yerel ActionSheet / Alert / Alert.prompt yerine.
// Çağrı biçimi react-native'inkiyle aynı; dosyalarda `ActionSheetIOS` ve `Alert` bu modülden alınır.
// <KatmanKok /> uygulamanın kökünde bir kez durur.
import { useEffect, useRef, useState } from 'react';
import { Animated, KeyboardAvoidingView, Modal, Platform, Pressable, ScrollView, StyleSheet, Text, TextInput, View } from 'react-native';
import { T, BASLIK_YAZI } from './tema';

type Buton = { text?: string; onPress?: (t?: string) => void; style?: 'default' | 'cancel' | 'destructive' };
type MenuSecenek = {
  options: string[]; cancelButtonIndex?: number; destructiveButtonIndex?: number | number[]; title?: string; message?: string;
};
type Durum =
  | { tur: 'menu'; s: MenuSecenek; cb: (i: number) => void }
  | { tur: 'uyari'; baslik: string; mesaj?: string; butonlar: Buton[] }
  | { tur: 'istem'; baslik: string; mesaj?: string; butonlar: Buton[]; varsayilan: string };

let ekle: (d: Durum) => void = () => {};
// kök bağlanmadan gelen çağrılar kaybolmasın
const bekleyen: Durum[] = [];
const gonder = (d: Durum) => { if (kokVar) ekle(d); else bekleyen.push(d); };
let kokVar = false;

export const ActionSheetIOS = {
  showActionSheetWithOptions(s: MenuSecenek, cb: (i: number) => void) { gonder({ tur: 'menu', s, cb }); },
};

export const Alert = {
  alert(baslik: string, mesaj?: string, butonlar?: Buton[], _secenek?: unknown) {
    gonder({ tur: 'uyari', baslik, mesaj, butonlar: butonlar?.length ? butonlar : [{ text: 'Tamam' }] });
  },
  prompt(baslik: string, mesaj?: string, butonlar?: Buton[] | ((t: string) => void), _tur?: string, varsayilan?: string) {
    const b: Buton[] = typeof butonlar === 'function'
      ? [{ text: 'Vazgeç', style: 'cancel' }, { text: 'Tamam', onPress: (t) => butonlar(t ?? '') }]
      : butonlar?.length ? butonlar : [{ text: 'Tamam' }];
    gonder({ tur: 'istem', baslik, mesaj, butonlar: b, varsayilan: varsayilan ?? '' });
  },
};

// kısa süren bildirim balonu ("Kopyalandı" gibi); uygulamanın kendi kağıt temasında
let toastGoster: (m: string) => void = () => {};
export const Toast = { goster: (m: string) => toastGoster(m) };

// iOS Switch yerine tema anahtarı (aynı props: value, onValueChange, accessibilityLabel, disabled)
export function Anahtar({ value, onValueChange, accessibilityLabel, disabled }:
  { value: boolean; onValueChange?: (v: boolean) => void; accessibilityLabel?: string; disabled?: boolean }) {
  const x = useRef(new Animated.Value(value ? 1 : 0)).current;
  useEffect(() => { Animated.timing(x, { toValue: value ? 1 : 0, duration: 160, useNativeDriver: true }).start(); }, [value, x]);
  return (
    <Pressable onPress={() => onValueChange?.(!value)} disabled={disabled} hitSlop={8} accessibilityRole="switch"
      accessibilityLabel={accessibilityLabel} accessibilityState={{ checked: value, disabled }}
      style={[s.iz, value ? s.izAcik : s.izKapali, disabled && { opacity: 0.5 }]}>
      <Animated.View style={[s.dugum, { transform: [{ translateX: x.interpolate({ inputRange: [0, 1], outputRange: [0, 20] }) }] }]} />
    </Pressable>
  );
}

export function KatmanKok() {
  const [toast, setToast] = useState<string | null>(null);
  const op = useRef(new Animated.Value(0)).current;
  const zaman = useRef<ReturnType<typeof setTimeout> | null>(null);
  useEffect(() => {
    toastGoster = (m) => {
      setToast(m); op.setValue(0);
      Animated.timing(op, { toValue: 1, duration: 140, useNativeDriver: true }).start();
      if (zaman.current) clearTimeout(zaman.current);
      zaman.current = setTimeout(() => Animated.timing(op, { toValue: 0, duration: 220, useNativeDriver: true }).start(() => setToast(null)), 1800);
    };
    return () => { toastGoster = () => {}; if (zaman.current) clearTimeout(zaman.current); };
  }, [op]);
  return (
    <>
      <PencereGovdesi />
      {toast ? (
        <Animated.View pointerEvents="none" style={[s.toast, { opacity: op }]}>
          <Text style={s.toastYazi}>{toast}</Text>
        </Animated.View>
      ) : null}
    </>
  );
}

function PencereGovdesi() {
  const [kuyruk, setKuyruk] = useState<Durum[]>([]);
  const [metin, setMetin] = useState('');
  const d = kuyruk[0];
  const sonId = useRef<Durum | null>(null);
  useEffect(() => {
    ekle = (x) => setKuyruk((k) => [...k, x]);
    kokVar = true;
    while (bekleyen.length) { const x = bekleyen.shift()!; setKuyruk((k) => [...k, x]); }
    return () => { kokVar = false; ekle = () => {}; };
  }, []);
  useEffect(() => {
    if (d && sonId.current !== d) { sonId.current = d; setMetin(d.tur === 'istem' ? d.varsayilan : ''); }
  }, [d]);
  if (!d) return null;
  // seçim geri çağrısı pencere kapandıktan sonra çalışsın (yeni pencere açabilir)
  const kapat = (sonra?: () => void) => { setKuyruk((k) => k.slice(1)); if (sonra) setTimeout(sonra, 60); };

  if (d.tur === 'menu') {
    const { options, cancelButtonIndex, destructiveButtonIndex, title, message } = d.s;
    const yikici = Array.isArray(destructiveButtonIndex) ? destructiveButtonIndex : [destructiveButtonIndex];
    const sec = (i: number) => kapat(() => d.cb(i));
    const vazgec = () => sec(cancelButtonIndex ?? -1);
    return (
      <Modal transparent animationType="slide" visible onRequestClose={vazgec} statusBarTranslucent>
        <Pressable style={s.arka} onPress={vazgec}>
          <Pressable style={s.sayfa} onPress={() => {}}>
            <View style={s.tutamac} />
            {title ? <Text style={s.baslik}>{title}</Text> : null}
            {message ? <Text style={s.mesaj}>{message}</Text> : null}
            <ScrollView bounces={false} style={{ maxHeight: 420 }}>
              {options.map((o, i) => (i === cancelButtonIndex ? null : (
                <Pressable key={i} onPress={() => sec(i)}
                  style={({ pressed }) => [s.satir, yikici.includes(i) && s.satirYikici, pressed && s.basili]}>
                  <Text style={[s.satirYazi, yikici.includes(i) && { color: T.hata }]}>{o}</Text>
                </Pressable>
              )))}
            </ScrollView>
            {cancelButtonIndex != null ? (
              <Pressable onPress={vazgec} style={({ pressed }) => [s.satir, s.vazgec, pressed && s.basili]}>
                <Text style={[s.satirYazi, { color: T.metin2, fontWeight: '600' }]}>{options[cancelButtonIndex]}</Text>
              </Pressable>
            ) : null}
          </Pressable>
        </Pressable>
      </Modal>
    );
  }

  const bas = (b: Buton) => kapat(() => b.onPress?.(d.tur === 'istem' ? metin : undefined));
  const iptal = d.butonlar.find((b) => b.style === 'cancel');
  const dis = () => { if (iptal || d.butonlar.length === 1) bas(iptal ?? d.butonlar[0]); };
  const yanyana = d.butonlar.length === 2;
  return (
    <Modal transparent animationType="fade" visible onRequestClose={dis} statusBarTranslucent>
      <KeyboardAvoidingView behavior={Platform.OS === 'ios' ? 'padding' : undefined} style={{ flex: 1 }}>
        <Pressable style={[s.arka, { justifyContent: 'center' }]} onPress={dis}>
          <Pressable style={s.kutu} onPress={() => {}}>
            {d.baslik ? <Text style={s.kutuBaslik}>{d.baslik}</Text> : null}
            {d.mesaj ? <Text style={s.kutuMesaj}>{d.mesaj}</Text> : null}
            {d.tur === 'istem' && (
              <TextInput style={s.girdi} value={metin} onChangeText={setMetin} autoFocus placeholderTextColor={T.metin3}
                selectionColor={T.vurgu} keyboardAppearance="light"
                onSubmitEditing={() => { const b = d.butonlar.find((x) => x.style !== 'cancel'); if (b) bas(b); }} />
            )}
            <View style={[s.butonlar, yanyana && { flexDirection: 'row' }]}>
              {d.butonlar.map((b, i) => {
                const iptalB = b.style === 'cancel', yikici = b.style === 'destructive';
                return (
                  <Pressable key={i} onPress={() => bas(b)}
                    style={({ pressed }) => [s.buton, yanyana && { flex: 1 },
                      iptalB ? s.butonIptal : yikici ? s.butonYikici : s.butonAna, pressed && { opacity: 0.7 }]}>
                    <Text style={[s.butonYazi, iptalB ? { color: T.metin } : yikici ? { color: T.hata } : { color: T.ustuneMetin }]}>
                      {b.text ?? 'Tamam'}
                    </Text>
                  </Pressable>
                );
              })}
            </View>
          </Pressable>
        </Pressable>
      </KeyboardAvoidingView>
    </Modal>
  );
}

const s = StyleSheet.create({
  iz: { width: 51, height: 31, borderRadius: 16, padding: 2, justifyContent: 'center', borderWidth: 1 },
  izAcik: { backgroundColor: T.vurgu, borderColor: T.vurgu },
  izKapali: { backgroundColor: T.yuzey3, borderColor: T.kenarKoyu },
  dugum: { width: 25, height: 25, borderRadius: 13, backgroundColor: '#FFFFFF', shadowColor: T.golge, shadowOpacity: 0.3, shadowRadius: 3,
    shadowOffset: { width: 0, height: 1 }, elevation: 2 },
  toast: { position: 'absolute', alignSelf: 'center', bottom: 110, backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenarKoyu,
    borderRadius: 18, paddingHorizontal: 18, paddingVertical: 10, shadowColor: T.golge, shadowOpacity: 0.2, shadowRadius: 12,
    shadowOffset: { width: 0, height: 4 }, elevation: 6 },
  toastYazi: { color: T.metin, fontSize: 14, fontWeight: '600' },
  arka: { flex: 1, backgroundColor: T.ortu, justifyContent: 'flex-end' },
  // alttan kayan sayfa
  sayfa: { backgroundColor: T.zemin, borderTopLeftRadius: 24, borderTopRightRadius: 24, paddingHorizontal: 14, paddingBottom: 30, paddingTop: 8,
    gap: 8, borderTopWidth: 1, borderColor: T.kenar },
  tutamac: { alignSelf: 'center', width: 38, height: 4, borderRadius: 2, backgroundColor: T.kenarKoyu, marginBottom: 6 },
  baslik: { color: T.metin, fontSize: 16, ...BASLIK_YAZI, fontWeight: '700', textAlign: 'center', paddingHorizontal: 8 },
  mesaj: { color: T.metin2, fontSize: 13, textAlign: 'center', paddingHorizontal: 8 },
  satir: { backgroundColor: T.yuzey, borderRadius: 16, borderWidth: 1, borderColor: T.kenar, paddingVertical: 15, alignItems: 'center', marginBottom: 8 },
  satirYikici: { backgroundColor: T.hataDolgu, borderColor: 'rgba(220,38,38,0.3)' },
  satirYazi: { color: T.metin, fontSize: 17, fontWeight: '600' },
  vazgec: { backgroundColor: T.yuzey2, borderColor: T.kenarKoyu, marginTop: 2, marginBottom: 0 },
  basili: { opacity: 0.65 },
  // ortadaki uyarı / istem kartı
  kutu: { backgroundColor: T.zemin, marginHorizontal: 28, borderRadius: 24, padding: 20, gap: 10, borderWidth: 1, borderColor: T.kenar,
    shadowColor: T.golge, shadowOpacity: 0.25, shadowRadius: 24, shadowOffset: { width: 0, height: 8 }, elevation: 8 },
  kutuBaslik: { color: T.metin, fontSize: 18, ...BASLIK_YAZI, fontWeight: '700', textAlign: 'center' },
  kutuMesaj: { color: T.metin2, fontSize: 14, lineHeight: 20, textAlign: 'center' },
  girdi: { color: T.metin, backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenarKoyu, borderRadius: 14, paddingHorizontal: 14,
    paddingVertical: 11, fontSize: 16, marginTop: 2 },
  butonlar: { gap: 8, marginTop: 6 },
  buton: { borderRadius: 14, paddingVertical: 13, alignItems: 'center' },
  butonAna: { backgroundColor: T.vurgu },
  butonIptal: { backgroundColor: T.yuzey, borderWidth: 1, borderColor: T.kenarKoyu },
  butonYikici: { backgroundColor: T.hataDolgu, borderWidth: 1, borderColor: 'rgba(220,38,38,0.3)' },
  butonYazi: { fontSize: 16, ...BASLIK_YAZI, fontWeight: '700' },
});
