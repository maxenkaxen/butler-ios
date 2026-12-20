#include <app.h>
#include <Elementary.h>
#include <Ecore_Input.h>
#include <efl_extension.h>
#include <audio_io.h>
#include <dlog.h>
#include <feedback.h>
#include <power.h>
#include <privacy_privilege_manager.h>
#include <pthread.h>
#include <stdio.h>
#include <math.h>
#include <string.h>
#include "voice.h"
#include "flock.h"
#include "link.h"
#include "reverse.h"
#include <stdlib.h>
#include <time.h>

#define LOG(...) dlog_print(DLOG_WARN, "ButlerCharm", __VA_ARGS__)
#define MIC "http://tizen.org/privilege/recorder"
#define ROWS 5
#define LAST (ROWS+1)
#define HOLD 0.26

typedef enum { WAIT, SCAN, CODE, CONFIRM, IDLE, TALK, FLUSH, THINK, RESULT, PROBLEM, FETCH, VERIFY, CARD, MORE, DECIDE, INFO } Phase;
typedef enum { FREE, TOUCH, BACK } Button;
static struct {
    Evas_Object *win, *canvas, *label[ROWS+2];
    Ecore_Timer *timer, *pulses;
    Ecore_Animator *animator;
    int remaining, choice;
    uint8_t action;
    double card_until, lively_until;
    char tag[17];
    Phase pressed_phase;
    int period;
    Ecore_Event_Handler *press, *release;
    bool active, locked, linked, opened, asked, pressed, moved, allow_hold, back_grabbed;
    Phase phase;
    Button button;
    double down, start, deadline, next_frame, retry, last_frame, clock, hint_at;
    int x,y;
    unsigned mtu;
    size_t outstanding;
    float energy, spin, compact;
    audio_in_h input;
    Voice voice;
    char code[7];
    char message[513];
    unsigned short line[514];
    int lines, page;
} app;
static pthread_mutex_t audio_lock = PTHREAD_MUTEX_INITIALIZER;

static void label(int index, const char *s, int px, int y, int brightness) {
    Evas_Object *o = app.label[index];
    evas_object_text_font_set(o,"Tizen:style=Regular",px);
    evas_object_text_text_set(o,s);
    int w,h;
    evas_object_geometry_get(o,NULL,NULL,&w,&h);
    evas_object_move(o,(SIDE-w)/2,y-h/2);
    evas_object_color_set(o,brightness,brightness,brightness,255);
    evas_object_show(o);
}

static void hide_labels(void) {
    for (int i=0;i<=LAST;++i) evas_object_hide(app.label[i]);
}

/* Mät med klockans egna typsnitt, utan att tolka texten som HTML.
   Dela långa ord vid hela UTF-8-tecken och behåll resten på nästa sida. */
static void wrap(void) {
    app.lines = app.page = 0;
    Evas_Object *test = app.label[1];
    evas_object_text_font_set(test,"Tizen:style=Regular",23);
    size_t start=0, n=strlen(app.message);
    while (start<n) {
        size_t end=start, word=start;
        app.line[app.lines++]=start;
        while (end<n) {
            if (app.message[end]==' ') word=end+1;
            size_t next=end+1;
            while (next<n && (app.message[next]&0xc0)==0x80) ++next;
            char keep=app.message[next];
            app.message[next]=0;
            evas_object_text_text_set(test,app.message+start);
            app.message[next]=keep;
            if (evas_object_text_horiz_advance_get(test)>262 && end!=start) {
                if (word>start) end=word;
                break;
            }
            end=next;
        }
        start=end;
        while (start<n && app.message[start]==' ') ++start;
    }
    app.line[app.lines]=n;
}

/* Enstaka korta pulser vid start, två vid svar, tre när ett val krävs. */
static Eina_Bool pulse(void *data) {
    if (app.active && app.remaining>0) {
        feedback_play_type(FEEDBACK_TYPE_VIBRATION,FEEDBACK_PATTERN_TAP);
        if (--app.remaining>0) return ECORE_CALLBACK_RENEW;
    }
    app.pulses=NULL;
    return ECORE_CALLBACK_CANCEL;
}

static void buzz(int count) {
    if (app.pulses) { ecore_timer_del(app.pulses); app.pulses=NULL; }
    if (!app.active || !count) return;
    app.remaining=count;
    if (pulse(NULL)) app.pulses=ecore_timer_add(.16,pulse,NULL);
}

static bool viewing(void) {
    return app.phase==CARD || app.phase==DECIDE || app.phase==MORE ||
           app.phase==INFO || app.phase==VERIFY || app.phase==FETCH;
}

static int choose(int x, int y) {
    if (y<162 || y>251) return 0;
    if (x>=61 && x<=151) return 0x12;
    if (x>=209 && x<=299) return 0x11;
    return 0;
}

static void option(int row, int x, const char *text, bool hot) {
    label(row,text,hot ? 32 : 27,207,hot ? 255 : 220);
    int w,h;
    evas_object_geometry_get(app.label[row],NULL,NULL,&w,&h);
    evas_object_move(app.label[row],x-w/2,207-h/2);
}

static void captions(void) {
    hide_labels();
    if (app.phase==WAIT) {
        label(0,"Öppna Charm i Butlern",20,237,230);
        label(1,"Sök iPhone",22,276,255);
    } else if (app.phase==SCAN) {
        label(0,"Söker iPhone",22,256,239);
    } else if (app.phase==CODE || app.phase==CONFIRM) {
        label(0,app.code,42,235,255);
        label(1,app.phase==CODE ? "Bekräfta på iPhone" : "Tryck om de stämmer",18,279,194);
    } else if (app.phase==VERIFY) {
        label(0,app.code,39,230,252);
        label(1,"Skriv i Charm på mobilen",16,274,200);
    } else if (app.phase==FETCH) {
        label(0,app.action==0x13 ? "Nytt samtal" :
                app.action==0x11 || app.action==0x12 ? "Skickar ditt val" : "Hämtar förslag",20,268,230);
    } else if (app.phase==DECIDE) {
        label(0,"Håll in ditt val",23,130,250);
        option(1,106,"Nej",app.choice==0x12);
        option(2,254,"Ja",app.choice==0x11);
        label(3,"Tillbaka",17,286,174);
    } else if (app.phase==IDLE) {
        label(0,"Håll in och prata",23,244,240);
        label(1,"↑  Förslag",17,286,178);
    } else if (app.phase==TALK) {
        label(0,"Lyssnar",23,256,245);
    } else if (app.phase==FLUSH) {
        label(0,"Skickar",21,274,206);
    } else if (app.phase==THINK && !app.lines) {
        label(0,"Tänker",21,264,224);
        if (!app.hint_at) label(1,"Tryck för att avbryta",16,291,164);
    } else {
        const char *head=app.phase==CARD || app.phase==MORE ? "Förslag" :
                         app.phase==INFO ? "Butlern" : app.phase==RESULT ? "Butlern" : app.phase==THINK ? "Du" : "Prova igen";
        label(0,head,17,100,170);
        int start=app.page*ROWS, rows=app.lines-start;
        if (rows>ROWS) rows=ROWS;
        int y=193-(rows-1)*15;
        for (int i=0;i<rows;++i) {
            int from=app.line[start+i], end=app.line[start+i+1];
            if (end>from && app.message[end-1]==' ') --end;
            char keep=app.message[end];
            app.message[end]=0;
            label(1+i,app.message+from,23,y+i*30,250);
            app.message[end]=keep;
        }
        char hint[48];
        if (app.phase==CARD && (app.page+1)*ROWS>=app.lines)
            snprintf(hint,sizeof hint,"Välj svar");
        else if (app.phase==MORE) snprintf(hint,sizeof hint,"Nästa förslag");
        else if (app.phase==INFO && app.lines<=ROWS) snprintf(hint,sizeof hint,"Klar");
        else if (app.lines>ROWS)
            snprintf(hint,sizeof hint,"‹    %d / %d    ›",app.page+1,(app.lines+ROWS-1)/ROWS);
        else snprintf(hint,sizeof hint,"%s",app.phase==THINK ? "Tänker" :
                      app.linked ? "Håll in och prata" : "Tryck för att söka");
        label(LAST,hint,17,298,174);
    }
}

static void show(Phase phase, const char *text) {
    app.phase=phase;
    app.choice=0;
    app.lively_until=ecore_time_get()+9;
    snprintf(app.message,sizeof app.message,"%s",text ? text : "");
    wrap();
    captions();
    app.next_frame=0;
}

static void frame(double now) {
    float dt=now-app.last_frame;
    if (dt<0 || dt>.15f) dt=.1f;
    app.last_frame=now;
    float target=0, progress=0;
    if (app.phase==TALK) {
        pthread_mutex_lock(&audio_lock);
        target=app.voice.level;
        pthread_mutex_unlock(&audio_lock);
        progress=(now-app.start)/VOICE_SECONDS;
        if (progress>1) progress=1;
    }
    if (app.phase==DECIDE && app.choice && !app.moved && app.button==TOUCH)
        progress=fminf(1,(now-app.down)/.85f);
    float spin=app.phase==FLUSH || app.phase==THINK || app.phase==FETCH;
    float compact=app.lines>0;
    app.energy+=(target-app.energy)*fminf(1,dt*13);
    app.spin+=(spin-app.spin)*fminf(1,dt*7);
    app.compact+=(compact-app.compact)*fminf(1,dt*12);
    const float speed[]={.78f,1.0f,1.12f,.62f};
    app.clock+=dt*(app.phase==WAIT ? .55 : speed[app.period]+app.energy*1.65);
    uint32_t *pixels=evas_object_image_data_get(app.canvas,EINA_TRUE);
    if (!pixels) return;
    flock_draw(pixels,evas_object_image_stride_get(app.canvas)/4,app.clock,
               app.energy,app.spin,app.compact,progress,app.period);
    evas_object_image_data_set(app.canvas,pixels);
    evas_object_image_data_update_add(app.canvas,0,0,SIDE,SIDE);
    bool live=app.phase==TALK || spin || app.button!=FREE || now<app.lively_until;
    app.next_frame=now+(live ? .014 : .031);
}

static Eina_Bool animate(void *data) {
    double now=ecore_time_get();
    if (app.active && now>=app.next_frame) frame(now);
    return ECORE_CALLBACK_RENEW;
}

static void daytime(void) {
    time_t timestamp=time(NULL);
    struct tm local;
    if (!localtime_r(&timestamp,&local)) return;
    int h=local.tm_hour;
    app.period=h<6 ? 3 : h<11 ? 0 : h<17 ? 1 : h<21 ? 2 : 3;
}

static void display_lock(bool enabled) {
    if (app.locked) device_power_release_lock(POWER_LOCK_DISPLAY);
    app.locked=enabled && device_power_request_lock(POWER_LOCK_DISPLAY,48000)==0;
}

static void samples(audio_in_h input, size_t nbytes, void *data) {
    const void *buf=NULL;
    unsigned len=0;
    if (audio_in_peek(input,&buf,&len)) return;
    if (buf && len) {
        pthread_mutex_lock(&audio_lock);
        voice_push(&app.voice,buf,len/sizeof(int16_t));
        pthread_mutex_unlock(&audio_lock);
    }
    audio_in_drop(input);
}

static void stop_mic(void) {
    if (!app.input) return;
    audio_in_unprepare(app.input);
    audio_in_unset_stream_cb(app.input);
    audio_in_destroy(app.input);
    app.input=NULL;
    LOG("mic off");
}

static void complete(Phase phase, const char *msg) {
    stop_mic();
    app.outstanding=0;
    voice_reset(&app.voice);
    display_lock(false);
    show(phase,msg);
}

static void permitted(ppm_call_cause_e cause, ppm_request_result_e result, const char *priv, void *data) {
    app.asked=false;
    if (result==PRIVACY_PRIVILEGE_MANAGER_REQUEST_RESULT_ALLOW_FOREVER) {
        LOG("microphone permission granted");
        show(app.linked ? IDLE : WAIT,NULL);
    } else show(PROBLEM,"Ge Butlern tillgång till mikrofonen i klockans inställningar.");
}

static bool microphone_allowed(void) {
    ppm_check_result_e state;
    if (!ppm_check_permission(MIC,&state)) {
        if (state==PRIVACY_PRIVILEGE_MANAGER_CHECK_RESULT_ALLOW) return true;
        if (state==PRIVACY_PRIVILEGE_MANAGER_CHECK_RESULT_ASK) {
            if (app.asked) return false;
            app.asked=true;
            if (!ppm_request_permission(MIC,permitted,NULL)) return false;
            app.asked=false;
        }
    }
    show(PROBLEM,"Tillåt mikrofonen för Butlern i klockans inställningar.");
    return false;
}

static void record(void) {
    if (!app.active || !app.linked || app.input || !microphone_allowed()) return;
    voice_reset(&app.voice);
    app.mtu=link_mtu();
    int err=audio_in_create(VOICE_RATE,AUDIO_CHANNEL_MONO,AUDIO_SAMPLE_TYPE_S16_LE,&app.input);
    if (!err) err=audio_in_set_stream_cb(app.input,samples,NULL);
    if (!err) err=audio_in_prepare(app.input);
    if (err) {
        LOG("mic error %d",err);
        complete(PROBLEM,"Kunde inte starta mikrofonen.");
        return;
    }
    LOG("mic on");
    app.start=ecore_time_get();
    app.deadline=app.start+VOICE_SECONDS;
    display_lock(true);
    show(TALK,NULL);
    buzz(1);
}

static void release(void) {
    stop_mic();
    voice_finish(&app.voice);
    if (!app.voice.produced && !app.voice.started && !app.outstanding) {
        complete(PROBLEM,"Jag hörde inget. Håll in lite längre.");
        return;
    }
    app.deadline=ecore_time_get()+20;
    show(FLUSH,NULL);
}

static void pump(void) {
    if (app.outstanding || !app.linked) return;
    uint8_t packet[VOICE_PACKET];
    pthread_mutex_lock(&audio_lock);
    size_t n=app.voice.produced ? voice_packet(&app.voice,app.mtu,packet) : 0;
    pthread_mutex_unlock(&audio_lock);
    if (n) {
        app.outstanding=n;
        if (!link_send(packet,n)) complete(PROBLEM,"Ljudet kom inte fram. Försök igen.");
    }
}

static void action(uint8_t kind) {
    if (!app.linked) return;
    uint8_t bytes[17]={kind};
    bool deciding=kind==0x11 || kind==0x12;
    if (deciding) {
        if (app.phase!=DECIDE || !app.tag[0] || ecore_time_get()>=app.card_until) {
            show(INFO,"Öppna förslaget igen.");
            return;
        }
        memcpy(bytes+1,app.tag,16);
    }
    memset(app.tag,0,sizeof app.tag);
    app.action=kind;
    if (!link_send(bytes,deciding ? 17 : 1)) {
        show(PROBLEM,"Kunde inte nå mobilen. Försök igen.");
        return;
    }
    app.deadline=ecore_time_get()+15;
    show(FETCH,NULL);
    display_lock(true);
}

static void from_phone(LinkEvent event, const char *msg) {
    if (!app.linked || !msg || (app.phase!=FETCH && app.phase!=VERIFY)) return;
    double now=ecore_time_get();
    if (event==ACCESS_CODE && strlen(msg)==6 && strspn(msg,"0123456789")==6) {
        snprintf(app.code,sizeof app.code,"%s",msg);
        show(VERIFY,NULL);
        app.deadline=now+90;
        display_lock(true);
        buzz(3);
    } else if (event==PROPOSAL && strlen(msg)>16 &&
               strspn(msg,"0123456789abcdefABCDEF")>=16) {
        memcpy(app.tag,msg,16);
        app.tag[16]=0;
        app.card_until=now+115;
        show(CARD,msg+16);
        display_lock(true);
        buzz(3);
    } else {
        display_lock(false);
        show(event==PHONE_ONLY ? MORE : INFO,event==PROPOSAL ? "Läs förslaget i mobilen." : msg);
        buzz(2);
    }
}

static void network(LinkEvent event, const char *msg) {
    switch (event) {
    case ACCESS_CODE:
    case NOTICE:
    case PROPOSAL:
    case PHONE_ONLY:
        from_phone(event,msg);
        break;
    case SCANNING_PHONE:
        app.linked=false;
        display_lock(true);
        show(SCAN,NULL);
        break;
    case COMPARE_CODE:
    case TAP_CODE:
        display_lock(true);
        snprintf(app.code,sizeof app.code,"%s",msg);
        show(event==COMPARE_CODE ? CODE : CONFIRM,NULL);
        break;
    case REVERSE_ERROR:
        app.linked=false;
        complete(PROBLEM,msg);
        break;
    case SEARCHING:
    case PAIR_PHONE:
    case LINK_FAILED:
        app.linked=false;
        if (event==PAIR_PHONE) complete(PROBLEM,"Parkoppla klockan med din iPhone via Bluetooth.");
        else if (event==LINK_FAILED) complete(PROBLEM,"Kontrollera Bluetooth på klockan och telefonen.");
        else if (app.phase!=RESULT) complete(WAIT,NULL);
        else captions();
        break;
    case READY:
        display_lock(false);
        app.linked=true;
        if (app.phase!=RESULT) show(IDLE,NULL);
        else captions();
        break;
    case SENT:
        if (!app.outstanding) break;
        pthread_mutex_lock(&audio_lock);
        voice_ack(&app.voice,app.outstanding);
        bool finished=app.voice.finished;
        pthread_mutex_unlock(&audio_lock);
        app.outstanding=0;
        if (finished) {
            LOG("audio sent");
            voice_reset(&app.voice);
            app.deadline=ecore_time_get()+17;
            app.hint_at=ecore_time_get()+5;
            show(THINK,NULL);
        } else pump();
        break;
    case HEARD:
        if (app.phase==THINK || app.phase==FLUSH) {
            app.outstanding=0;
            voice_reset(&app.voice);
            app.deadline=ecore_time_get()+60;
            show(THINK,msg);
        }
        break;
    case ANSWER:
    case PHONE_ERROR:
        if (app.phase==THINK || app.phase==FLUSH || (event==PHONE_ERROR && app.phase==TALK)) {
            complete(event==ANSWER && *msg ? RESULT : PROBLEM,*msg ? msg : "Telefonen skickade ett tomt svar.");
            buzz(event==ANSWER ? 2 : 3);
        }
        break;
    }
}

static void open_link(void) {
    if (app.opened) link_close();
    show(WAIT,NULL);
    app.opened=link_open(network);
    if (!app.opened) {
        app.retry=ecore_time_get()+12;
        show(PROBLEM,"Kunde inte starta Bluetooth. Slå på det och tryck igen.");
    }
}

static Eina_Bool tick(void *data) {
    double now=ecore_time_get();
    if (app.active && !app.opened && now>=app.retry) open_link();
    if (app.opened && (app.active || app.phase==FLUSH || app.phase==THINK || reverse_active())) link_tick(now);
    if (app.active && app.button!=FREE && !app.pressed && !app.moved && now-app.down>=HOLD) {
        app.pressed=true;
        if (app.allow_hold && (app.phase==IDLE || app.phase==RESULT || app.phase==PROBLEM)) record();
    }
    if ((app.phase==FETCH || app.phase==VERIFY) && now>=app.deadline) {
        display_lock(false);
        show(INFO,"Öppna Charm i mobilen och försök igen.");
    }
    if ((app.phase==CARD || app.phase==DECIDE) && now>=app.card_until) {
        display_lock(false);
        memset(app.tag,0,sizeof app.tag);
        show(INFO,"Tiden gick ut. Hämta förslaget igen.");
    }
    if (app.phase==TALK && now>=app.deadline) release();
    if (app.phase==THINK && !app.lines && app.hint_at && now>app.hint_at) {
        app.hint_at=0;
        captions();
    }
    if ((app.phase==FLUSH || app.phase==THINK) && now>=app.deadline)
        complete(PROBLEM,"Inget svar från telefonen. Försök igen.");
    if (app.phase==TALK || app.phase==FLUSH) pump();
    if (!app.animator && app.active && now>=app.next_frame) frame(now);
    double delay=(app.phase==TALK || app.phase==FLUSH) ? .012 :
                 !app.active ? 1 : app.button!=FREE || app.phase==THINK ? .025 : .05;
    ecore_timer_interval_set(app.timer,delay);
    return ECORE_CALLBACK_RENEW;
}

static void down(Button button, int x, int y) {
    if (!app.active || app.button!=FREE || app.asked) return;
    app.allow_hold=app.linked && (app.phase==IDLE || app.phase==RESULT || app.phase==PROBLEM);
    app.button=button;
    app.pressed_phase=app.phase;
    app.down=ecore_time_get();
    app.lively_until=app.down+9;
    if (app.phase==DECIDE && button==TOUCH) {
        app.choice=choose(x,y);
        captions();
    }
    app.x=x; app.y=y;
    app.moved=app.pressed=false;
}

static void up(Button button, int x, int y) {
    if (app.button!=button) return;
    app.button=FREE;
    if (app.phase==TALK) { release(); return; }
    if (app.pressed_phase!=app.phase) return;
    if (viewing()) {
        int dx=x-app.x,dy=y-app.y;
        if (button==BACK || (dy>55 && abs(dy)>abs(dx))) {
            if (app.phase==DECIDE) { app.phase=CARD; captions(); }
            else {
                memset(app.tag,0,sizeof app.tag);
                display_lock(false);
                show(app.linked ? IDLE : WAIT,NULL);
            }
            return;
        }
        if (app.phase==DECIDE) {
            int pick=app.choice;
            app.choice=0;
            if (pick && choose(x,y)==pick && !app.moved && ecore_time_get()-app.down>=.85)
                action((uint8_t)pick);
            else if (!app.moved && y>258) { app.phase=CARD; captions(); }
            else captions();
            return;
        }
        if (app.phase==FETCH || app.phase==VERIFY) return;
        if (app.phase==INFO && app.lines<=ROWS) { show(IDLE,NULL); return; }
        if (dx<-48 && abs(dx)>abs(dy) && (app.phase==CARD || app.phase==MORE)) {
            action(0x14);
            return;
        }
        bool last=(app.page+1)*ROWS>=app.lines;
        if (app.phase==CARD && last && !app.moved && y>=261) {
            app.phase=DECIDE;
            app.choice=0;
            captions();
            return;
        }
        if (app.phase==MORE && !app.moved) { action(0x14); return; }
        if (dx>45 || (!app.moved && x<120)) {
            if (app.page>0) --app.page;
        } else if (!last) ++app.page;
        else if (app.phase==INFO) show(IDLE,NULL);
        captions();
        return;
    }
    if (button==TOUCH && app.linked && (app.phase==IDLE || app.phase==RESULT || app.phase==PROBLEM)) {
        int dy=y-app.y;
        if (abs(dy)>60 && abs(dy)>abs(x-app.x)) {
            action(dy<0 ? 0x10 : 0x13);
            return;
        }
        if (app.phase==IDLE && !app.moved && y>=269) { action(0x10); return; }
    }
    if (app.pressed) return;
    if (button==BACK) {
        if (app.phase==RESULT && app.linked) show(IDLE,NULL);
        else ui_app_exit();
        return;
    }
    if (app.phase==THINK && !app.moved && (!app.lines || y>268)) {
        complete(app.linked ? IDLE : WAIT,NULL);
        return;
    }
    if (app.phase==CONFIRM) { reverse_accept(); return; }
    if (app.phase==WAIT || (app.phase==PROBLEM && !app.linked && app.opened)) {
        link_find_phone();
        return;
    }
    if (app.lines>ROWS) {
        int dx=x-app.x,dy=y-app.y;
        int direction=abs(dx)>abs(dy) ? dx : dy;
        if (direction>22 || (!app.moved && x<130)) {
            if (app.page>0) --app.page;
        } else app.page=(app.page+1)%((app.lines+ROWS-1)/ROWS);
        captions();
    } else if (app.phase==PROBLEM && !app.linked) open_link();
    else if (app.phase==RESULT || app.phase==PROBLEM) show(IDLE,NULL);
}

static void touch_down(void *data, Evas *e, Evas_Object *o, void *event) {
    Evas_Event_Mouse_Down *ev=event;
    down(TOUCH,ev->canvas.x,ev->canvas.y);
}
static void touch_move(void *data, Evas *e, Evas_Object *o, void *event) {
    Evas_Event_Mouse_Move *ev=event;
    if (app.button==TOUCH && (abs(ev->cur.canvas.x-app.x)>20 || abs(ev->cur.canvas.y-app.y)>20))
        app.moved=true;
}
static void touch_up(void *data, Evas *e, Evas_Object *o, void *event) {
    Evas_Event_Mouse_Up *ev=event;
    up(TOUCH,ev->canvas.x,ev->canvas.y);
}
static bool is_back(const char *key) {
    return key && (!strcmp(key,"XF86Back") || !strcmp(key,"Back"));
}
/* På klockan kan fokus ligga på fönstret även när bilden är synlig.
   Läs bara bakåtknappen när just den här appen är i förgrunden. */
static Eina_Bool hardware(void *data, int type, void *event) {
    Ecore_Event_Key *ev=event;
    if (!app.active || !ev || (!is_back(ev->keyname) && !is_back(ev->key)))
        return ECORE_CALLBACK_PASS_ON;
    if (type==ECORE_EVENT_KEY_DOWN) {
        if (app.button!=BACK) LOG("back down");
        down(BACK,0,0);
    } else {
        LOG("back up");
        up(BACK,0,0);
    }
    return ECORE_CALLBACK_DONE;
}

static bool create(void *data) {
    app.win=elm_win_util_standard_add("butlercharm","Butlern");
    if (!app.win) return false;
    elm_win_autodel_set(app.win,EINA_TRUE);
    elm_win_indicator_mode_set(app.win,ELM_WIN_INDICATOR_HIDE);
    Evas *screen=evas_object_evas_get(app.win);
    app.canvas=evas_object_image_filled_add(screen);
    evas_object_image_size_set(app.canvas,SIDE,SIDE);
    evas_object_image_alpha_set(app.canvas,EINA_FALSE);
    evas_object_size_hint_weight_set(app.canvas,EVAS_HINT_EXPAND,EVAS_HINT_EXPAND);
    elm_win_resize_object_add(app.win,app.canvas);
    evas_object_event_callback_add(app.canvas,EVAS_CALLBACK_MOUSE_DOWN,touch_down,NULL);
    evas_object_event_callback_add(app.canvas,EVAS_CALLBACK_MOUSE_MOVE,touch_move,NULL);
    evas_object_event_callback_add(app.canvas,EVAS_CALLBACK_MOUSE_UP,touch_up,NULL);
    app.press=ecore_event_handler_add(ECORE_EVENT_KEY_DOWN,hardware,NULL);
    app.release=ecore_event_handler_add(ECORE_EVENT_KEY_UP,hardware,NULL);
    evas_object_show(app.canvas);
    for (int i=0;i<=LAST;++i) {
        app.label[i]=evas_object_text_add(screen);
        evas_object_pass_events_set(app.label[i],EINA_TRUE);
    }
    evas_object_resize(app.win,SIDE,SIDE);
    evas_object_show(app.win);
    feedback_initialize();
    daytime();
    ecore_animator_frametime_set(1.0/60.0);
    show(WAIT,NULL);
    frame(ecore_time_get());
    app.timer=ecore_timer_add(.05,tick,NULL);
    LOG("started");
    return true;
}

static void pause_app(void *data) {
    app.active=false;
    buzz(0);
    if (app.animator) { ecore_animator_del(app.animator); app.animator=NULL; }
    if (app.phase==DECIDE) { app.phase=CARD; app.choice=0; captions(); }
    if (app.back_grabbed) eext_win_keygrab_unset(app.win,"XF86Back");
    app.back_grabbed=false;
    app.button=FREE;
    if (app.phase==TALK) release();
    display_lock(false);
}

static void resume_app(void *data) {
    app.active=true;
    daytime();
    app.lively_until=ecore_time_get()+9;
    if (!app.animator) app.animator=ecore_animator_add(animate,NULL);
    if (!app.back_grabbed) app.back_grabbed=eext_win_keygrab_set(app.win,"XF86Back");
    LOG("back enabled %d",app.back_grabbed);
    evas_object_focus_set(app.canvas,EINA_TRUE);
    ecore_timer_reset(app.timer);
    app.next_frame=0;
}

static void terminate(void *data) {
    buzz(0);
    if (app.animator) ecore_animator_del(app.animator);
    if (app.press) ecore_event_handler_del(app.press);
    if (app.release) ecore_event_handler_del(app.release);
    if (app.timer) ecore_timer_del(app.timer);
    stop_mic();
    display_lock(false);
    if (app.opened) link_close();
    feedback_deinitialize();
}

int main(int argc, char **argv) {
    ui_app_lifecycle_callback_s callbacks={0};
    callbacks.create=create;
    callbacks.pause=pause_app;
    callbacks.resume=resume_app;
    callbacks.terminate=terminate;
    return ui_app_main(argc,argv,&callbacks,NULL);
}
