import wave, math, struct, sys
SR=44100
def zil(notalar, toplam, yol, ses=0.5):
    n=int(SR*toplam); buf=[0.0]*n
    for (f,bas,sure) in notalar:
        for i in range(int(SR*sure)):
            t=i/SR; j=int(SR*bas)+i
            if j>=n: break
            zarf=min(1,t/0.006)*math.exp(-t*(5.5/sure))
            v=math.sin(2*math.pi*f*t)+0.3*math.sin(2*math.pi*2*f*t)+0.08*math.sin(2*math.pi*3*f*t)
            buf[j]+=v*zarf
    m=max(abs(x) for x in buf); 
    fade=int(SR*0.02)
    for i in range(fade): buf[n-1-i]*=i/fade
    w=wave.open(yol,'wb'); w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
    w.writeframes(b''.join(struct.pack('<h',int(x/m*ses*32767)) for x in buf)); w.close()
# yükselen "dıling": E5 -> B5
zil([(659.26,0,0.22),(987.77,0.11,0.29)],0.40,'/tmp/sesler/dinle.wav')
# alçalan bitiş: B5 -> E5 (yumuşak)
zil([(987.77,0,0.18),(659.26,0.10,0.26)],0.36,'/tmp/sesler/bitis.wav',0.42)
