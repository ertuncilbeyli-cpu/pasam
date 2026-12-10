// PasamCanli.swift'teki PasamCanliModul'ü React Native'e tanıtır (Canlı Etkinlik aç/kapa).
#import <React/RCTBridgeModule.h>

@interface RCT_EXTERN_MODULE(PasamCanliModul, NSObject)
RCT_EXTERN_METHOD(ayarla:(BOOL)acik)
RCT_EXTERN_METHOD(kalici:(BOOL)deger)
@end
