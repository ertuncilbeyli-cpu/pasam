// Akışlı ses köprüsü (ios/Pasam/PasamAkisSes.swift). Servis ayarı canli_akisli_ses açıkken cümlenin sesi bitmeden
// "ses_parca" mesajlarıyla (16 bit PCM) gelir; yerel oynatıcı ilk parçayı alır almaz çalar.
// Modül yoksa (eski derleme, Android) akisVar=false: servise akis yeteneği bildirilmez, eski wav yolu sürer.
//
// Akışlı kayıt (canlı ses adım 4): kayitBasla → 100 ms'de bir kayitAl (250 ms'lik PCM parçaları + konuşma bitti mi)
// → kayitBitir (kalan parça + yedek m4a dosyası). Modülde yoksa (eski derleme) uygulama expo-audio m4a yolunu kullanır.
import { NativeModules } from 'react-native';

export type KayitDurumu = { parcalar: string[]; seviye: number; konustu: boolean; bitsin: boolean; sure: number };

type AkisModul = {
  ekle(veri: string, nesil: number, sr: number, son: boolean, metinler: string[] | null): void;
  sustur(): void;
  durum(): Promise<{ caliyor: boolean; basladi?: string[][] }>;
  kayitBasla?(sessizEsik: number): Promise<boolean>;
  kayitAl?(): Promise<KayitDurumu>;
  kayitBitir?(): Promise<{ parcalar: string[]; uri: string }>;
  kayitIptal?(): void;
};

export const akisModul: AkisModul | undefined = NativeModules.PasamAkisSes;
export const akisVar = !!akisModul;
export const akisKayitVar = !!akisModul?.kayitBasla;
