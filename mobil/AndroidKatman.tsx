// Eski ad korunuyor: ActionSheetIOS / alertPrompt / <AndroidKatman /> artık iki platformda da
// uygulamanın "Açık kağıt" temalı Katman.tsx bileşenlerini kullanır (yerel iOS/Android pencereleri yerine).
import { ActionSheetIOS, Alert, KatmanKok } from './Katman';

export { ActionSheetIOS };
export const alertPrompt = Alert.prompt;
export const AndroidKatman = KatmanKok;
