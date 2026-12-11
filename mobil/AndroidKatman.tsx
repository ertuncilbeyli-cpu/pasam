// Android'de iOS'a özgü ActionSheetIOS ve Alert.prompt yok. Aynı çağrı biçimiyle çalışan karşılıklar:
//   ActionSheetIOS.showActionSheetWithOptions(...)  → iOS'ta sistemin menüsü, Android'de alttan açılan liste
//   alertPrompt(...)                                → iOS'ta Alert.prompt, Android'de metin kutulu pencere
// <AndroidKatman /> uygulamanın kökünde bir kez durur (iOS'ta hiçbir şey çizmez).
import { useEffect, useState } from 'react';
import { ActionSheetIOS as IOSMenu, Alert, Modal, Platform, Pressable, StyleSheet, Text, TextInput, View } from 'react-native';

type MenuSecenek = {
  options: string[]; cancelButtonIndex?: number; destructiveButtonIndex?: number | number[]; title?: string; message?: string;
};
type Buton = { text?: string; onPress?: (t?: string) => void; style?: 'default' | 'cancel' | 'destructive' };
type Durum =
  | { tur: 'menu'; s: MenuSecenek; cb: (i: number) => void }
  | { tur: 'istem'; baslik: string; mesaj?: string; butonlar: Buton[]; varsayilan: string }
  | null;

let goster: (d: Durum) => void = () => {};

export const ActionSheetIOS = {
  showActionSheetWithOptions(s: MenuSecenek, cb: (i: number) => void) {
    if (Platform.OS === 'ios') return IOSMenu.showActionSheetWithOptions(s, cb);
    goster({ tur: 'menu', s, cb });
  },
};

export function alertPrompt(
  baslik: string, mesaj?: string, butonlar?: Buton[] | ((t: string) => void), tur?: 'plain-text' | 'secure-text', varsayilan?: string,
) {
  if (Platform.OS === 'ios') return Alert.prompt(baslik, mesaj, butonlar as any, tur, varsayilan);
  const b: Buton[] = typeof butonlar === 'function'
    ? [{ text: 'Vazgeç', style: 'cancel' }, { text: 'Tamam', onPress: (t) => butonlar(t ?? '') }]
    : butonlar ?? [{ text: 'Tamam' }];
  goster({ tur: 'istem', baslik, mesaj, butonlar: b, varsayilan: varsayilan ?? '' });
}

export function AndroidKatman() {
  const [d, setD] = useState<Durum>(null);
  const [metin, setMetin] = useState('');
  useEffect(() => {
    goster = (x) => { setMetin(x && x.tur === 'istem' ? x.varsayilan : ''); setD(x); };
    return () => { goster = () => {}; };
  }, []);
  if (Platform.OS === 'ios' || !d) return null;
  const kapat = () => setD(null);

  if (d.tur === 'menu') {
    const { options, cancelButtonIndex, destructiveButtonIndex, title, message } = d.s;
    const yikici = Array.isArray(destructiveButtonIndex) ? destructiveButtonIndex : [destructiveButtonIndex];
    const sec = (i: number) => { kapat(); d.cb(i); };
    const vazgec = () => sec(cancelButtonIndex ?? -1);
    return (
      <Modal transparent animationType="slide" visible onRequestClose={vazgec}>
        <Pressable style={s.arka} onPress={vazgec}>
          <Pressable style={s.sayfa} onPress={() => {}}>
            {title ? <Text style={s.baslik}>{title}</Text> : null}
            {message ? <Text style={s.mesaj}>{message}</Text> : null}
            {options.map((o, i) => (i === cancelButtonIndex ? null : (
              <Pressable key={i} style={s.satir} onPress={() => sec(i)} android_ripple={{ color: '#333' }}>
                <Text style={[s.yazi, yikici.includes(i) && s.kirmizi]}>{o}</Text>
              </Pressable>
            )))}
            {cancelButtonIndex != null ? (
              <Pressable style={[s.satir, s.vazgec]} onPress={vazgec} android_ripple={{ color: '#333' }}>
                <Text style={s.yazi}>{options[cancelButtonIndex]}</Text>
              </Pressable>
            ) : null}
          </Pressable>
        </Pressable>
      </Modal>
    );
  }

  const bas = (b: Buton) => { kapat(); b.onPress?.(metin); };
  return (
    <Modal transparent animationType="fade" visible onRequestClose={kapat}>
      <View style={[s.arka, { justifyContent: 'center' }]}>
        <View style={s.kutu}>
          <Text style={s.baslik}>{d.baslik}</Text>
          {d.mesaj ? <Text style={s.mesaj}>{d.mesaj}</Text> : null}
          <TextInput style={s.girdi} value={metin} onChangeText={setMetin} autoFocus placeholderTextColor="#777"
            onSubmitEditing={() => { const b = d.butonlar.find((x) => x.style !== 'cancel'); if (b) bas(b); }} />
          <View style={s.butonlar}>
            {d.butonlar.map((b, i) => (
              <Pressable key={i} onPress={() => bas(b)} style={s.buton}>
                <Text style={[s.butonYazi, b.style === 'destructive' && s.kirmizi, b.style === 'cancel' && { color: '#aaa' }]}>
                  {b.text ?? 'Tamam'}
                </Text>
              </Pressable>
            ))}
          </View>
        </View>
      </View>
    </Modal>
  );
}

const s = StyleSheet.create({
  arka: { flex: 1, backgroundColor: 'rgba(0,0,0,0.5)', justifyContent: 'flex-end' },
  sayfa: { backgroundColor: '#1c1c20', borderTopLeftRadius: 18, borderTopRightRadius: 18, paddingBottom: 18, paddingTop: 8 },
  kutu: { backgroundColor: '#1c1c20', marginHorizontal: 24, borderRadius: 18, padding: 18 },
  baslik: { color: '#fff', fontSize: 16, fontWeight: '600', paddingHorizontal: 18, paddingVertical: 8 },
  mesaj: { color: '#aaa', fontSize: 13, paddingHorizontal: 18, paddingBottom: 8 },
  satir: { paddingVertical: 15, paddingHorizontal: 22 },
  vazgec: { borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: '#333', marginTop: 4 },
  yazi: { color: '#fff', fontSize: 16 },
  kirmizi: { color: '#ff5a4d' },
  girdi: { color: '#fff', borderWidth: 1, borderColor: '#333', borderRadius: 10, paddingHorizontal: 12, paddingVertical: 10,
    marginHorizontal: 18, marginTop: 6, fontSize: 16 },
  butonlar: { flexDirection: 'row', justifyContent: 'flex-end', gap: 8, marginTop: 14, paddingHorizontal: 10 },
  buton: { paddingVertical: 8, paddingHorizontal: 12 },
  butonYazi: { color: '#ff7320', fontSize: 15, fontWeight: '600' },
});
