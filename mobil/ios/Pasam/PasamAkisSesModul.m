// PasamAkisSes.swift'teki akışlı ses oynatıcısını React Native'e tanıtır (servis "ses_parca" mesajları).
#import <React/RCTBridgeModule.h>

@interface RCT_EXTERN_MODULE(PasamAkisSes, NSObject)
RCT_EXTERN_METHOD(ekle:(NSString *)veri nesil:(double)nesil sr:(double)sr son:(BOOL)son metinler:(NSArray *)metinler)
RCT_EXTERN_METHOD(sustur)
RCT_EXTERN_METHOD(durum:(RCTPromiseResolveBlock)coz reddet:(RCTPromiseRejectBlock)reddet)
RCT_EXTERN_METHOD(kayitBasla:(double)sessizEsik coz:(RCTPromiseResolveBlock)coz reddet:(RCTPromiseRejectBlock)reddet)
RCT_EXTERN_METHOD(kayitAl:(RCTPromiseResolveBlock)coz reddet:(RCTPromiseRejectBlock)reddet)
RCT_EXTERN_METHOD(kayitBitir:(RCTPromiseResolveBlock)coz reddet:(RCTPromiseRejectBlock)reddet)
RCT_EXTERN_METHOD(kayitIptal)
@end
