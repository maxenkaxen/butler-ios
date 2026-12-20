#ifdef NDEBUG
#undef NDEBUG
#endif
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include "voice.h"
#include "flock.h"

static Voice voice;
static uint8_t packet[VOICE_PACKET], second[VOICE_PACKET];

static void reference(void) {
    /* Känd sekvens kodad med syskonprojektets charm-pc.py. */
    const int16_t pcm[]={0,1,-1,50,-100,2000,-32768,32767,0,2345,-987,10000,-1,123,123,123};
    const uint8_t expected[]={0x10,0x79,0x7f,0x7f,0x7a,0x7f,0x0a,0x08};
    for (int i=0;i<2;++i) {
        voice_reset(&voice);
        voice_push(&voice,pcm,3);
        voice_push(&voice,pcm+3,13);
        voice_finish(&voice);
        assert(voice.produced==sizeof expected);
        assert(!memcmp(voice.bytes,expected,sizeof expected));
        assert(voice.level>0 && voice.level<=1);
    }
    voice_reset(&voice);
    voice_push(&voice,pcm,15);
    voice_finish(&voice);
    assert(voice.produced==8 && voice.bytes[7]==8);
}

static void stream(unsigned mtu) {
    int16_t data[513];
    for (int i=0;i<513;++i) data[i]=(int16_t)(i*127-32768);
    voice_reset(&voice);
    assert(voice_packet(&voice,mtu,packet)==1 && packet[0]==1);
    voice_ack(&voice,1);
    assert(!voice_packet(&voice,mtu,packet));
    size_t position=0, seq=0;
    for (int j=0;j<=800;++j) {
        if (j==800) voice_finish(&voice);
        else voice_push(&voice,data,513);
        size_t len;
        while ((len=voice_packet(&voice,mtu,packet))) {
            assert(len<=VOICE_PACKET && len<=mtu-3);
            assert(voice_packet(&voice,mtu,second)==len && !memcmp(second,packet,len));
            if (packet[0]==3) assert(len==1 && j==800 && position==VOICE_CAPACITY);
            else {
                assert(len>2 && packet[0]==2 && packet[1]==(uint8_t)seq);
                assert(!memcmp(voice.bytes+position,packet+2,len-2));
                position+=len-2;
                ++seq;
            }
            voice_ack(&voice,len);
        }
    }
    assert(position==VOICE_CAPACITY && voice.finished && seq>256);
}

static void utf8(void) {
    char out[32];
    const uint8_t sample[]="  Åä\n  ö  \xf0\x9f\x98\x80 \xc3";
    text_clean(out,sizeof out,sample,sizeof sample-1);
    assert(!strcmp(out,"Åä ö \xf0\x9f\x98\x80"));
    assert(text_clean(out,5,sample,sizeof sample-1)==4 && !strcmp(out,"Åä"));
    const uint8_t broken[]={'a',0xed,0xa0,0x80};
    assert(text_clean(out,sizeof out,broken,sizeof broken)==1 && !strcmp(out,"a"));
    assert(!text_clean(out,0,NULL,0));
}

static void animation(void) {
    static uint32_t pixels[SIDE*(SIDE+2)];
    for (int i=0;i<30;++i) {
        flock_draw(pixels,SIDE+2,1.37f*i,i%2,i%3*.5f,i%5*.25f,i/29.f,i%4);
        int white=0;
        for (int j=0;j<SIDE;++j) {
            assert(!pixels[j*(SIDE+2)+SIDE] && !pixels[j*(SIDE+2)+SIDE+1]);
            for (int k=0;k<SIDE;++k) if ((pixels[j*(SIDE+2)+k]&255)>128) ++white;
        }
        assert(white>100 && white<14000);
    }
}

int main(void) {
    reference();
    stream(23); stream(185); stream(247); stream(517);
    utf8();
    animation();
    puts("OK: IMA ADPCM, 24 s, fyra paketstorlekar, sekvensbyte, UTF-8 och 30 bildrutor");
    return 0;
}
