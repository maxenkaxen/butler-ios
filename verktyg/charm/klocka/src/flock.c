#include "flock.h"
#include <math.h>

#define TAU 6.28318530718f
#define BIRDS 336
typedef struct { float u, height, depth, pace, sparkle; } Bird;
static Bird birds[BIRDS];
static uint32_t seed = 3759;
static float unit(void) {
    seed = seed * 1664525u + 1013904223u;
    return (seed >> 8) * (1.0f/16777216.0f);
}

static void init(void) {
    for (int i=0; i<BIRDS; ++i) {
        Bird *p = birds+i;
        p->u = unit();
        p->height = (unit()+unit()+unit()-1.5f)*0.84f;
        p->depth = unit()*2-1;
        p->pace = 0.036f+0.026f*unit();
        p->sparkle = unit();
    }
}

static uint32_t white(int n) { return 0xff000000u | ((uint32_t)(n>255 ? 255 : n)*0x10101u); }

/* Vita streck med mjuka kanter. Rörelsen projiceras från flockens djup. */
static void streak(uint32_t *pixels, int stride, float x, float y, float vx, float vy,
                   float radius, float light) {
    float x0=x-vx*.5f, y0=y-vy*.5f;
    float inv=1.0f/(vx*vx+vy*vy+0.0001f);
    int w=(int)(fabsf(vx)*.5f+radius+1.5f), h=(int)(fabsf(vy)*.5f+radius+1.5f);
    for (int j=(int)y-h; j<=(int)y+h; ++j) {
        if ((unsigned)j>=SIDE) continue;
        for (int i=(int)x-w; i<=(int)x+w; ++i) {
            if ((unsigned)i>=SIDE) continue;
            float dx=i-x0, dy=j-y0;
            float k=(dx*vx+dy*vy)*inv;
            k=k<0 ? 0 : k>1 ? 1 : k;
            dx-=k*vx; dy-=k*vy;
            float d=dx*dx+dy*dy, r=radius+.5f;
            if (d>=r*r) continue;
            float a=r-sqrtf(d);
            uint32_t *pixel=pixels+j*stride+i;
            *pixel=white((*pixel&255)+(int)(light*(a>1?1:a)));
        }
    }
}

void flock_draw(uint32_t *pixels, int stride, float t, float energy,
                float gathering, float compact, float progress, int period) {
    if (!birds[0].pace) init();
    float scale=1-.58f*compact;
    float center=159-95*compact;
    float mood=period==0 ? .8f : period==2 ? -1.f : period==3 ? .45f : 0;
    float wing=period==3 ? .69f : period==0 ? 1.17f : 1;
    float moon_x=180+scale*(9*sinf(.61f*t)-7+24*mood);
    float moon_y=center+scale*(-27+6*cosf(.88f*t));
    float radius=scale*(12.5f+energy*6+1.2f*sinf(t*2.15f));
    float halo=scale*(73+energy*16);
    for (int j=0; j<SIDE; ++j) {
        uint32_t *row=pixels+j*stride;
        for (int i=0; i<SIDE; ++i) row[i]=0xff000000u;
        float dy=j-moon_y;
        if (fabsf(dy)>=halo) continue;
        for (int i=(int)(moon_x-halo); i<moon_x+halo; ++i) {
            float dx=i-moon_x, d=sqrtf(dx*dx+dy*dy);
            if (d>halo) continue;
            float glow=1-d/halo;
            float edge=radius+.5f-d;
            float opacity=edge<0 ? 0 : edge>1 ? 1 : edge;
            row[i]=white((int)(255*opacity+glow*glow*glow*(90+energy*65)));
        }
    }
    for (int i=0; i<BIRDS; ++i) {
        Bird p=birds[i];
        float f=p.u+p.pace*t;
        float u=f-(int)f;
        float x=2*u-1;
        float taper=1-x*x;
        float phase=(3.85f+.46f*mood)*x-1.05f*t+.45f+mood;
        float flutter=sinf(t*(2+p.sparkle)+TAU*p.u);
        float width=16+28*taper+10*cosf(phase)+energy*46;
        float y=(21*wing+16*energy)*sinf(phase)+12*sinf(x*2.7f+t*.61f)-(13+10*mood)*x+11;
        y+=width*p.height+flutter*(3+energy*11)+p.depth*7;
        float slope=((21*wing+16*energy)*(3.85f+.46f*mood)*cosf(phase)+32.4f*cosf(x*2.7f+t*.61f)-13-10*mood)/147;
        float ax=x*147, ay=y;
        float angle=u*TAU+t*1.52f+p.depth*.32f;
        float r=67+32*p.height+8*flutter;
        float c=cosf(angle),s=sinf(angle);
        ax+=gathering*(c*r*1.2f-ax);
        ay+=gathering*(s*r*.72f-c*r*.23f-ay);
        float depth=.5f+.5f*p.depth;
        float size=(1.15f+2.6f*depth+1.2f*energy)*scale;
        float vx=size*(1-gathering*(1+s));
        float vy=size*(slope+.23f*flutter+gathering*(.8f*c+.22f*s-slope));
        float alpha=(79+155*depth+28*p.sparkle)*(taper>.23f ? 1 : taper/.23f);
        streak(pixels,stride,180+scale*ax,center+scale*ay,vx,vy,
               (.45f+.53f*depth)*(.58f+.42f*scale),alpha);
    }
    if (progress>0) {
        for (int j=0; j<800*progress && j<800; ++j) {
            float a=j*(TAU/800);
            streak(pixels,stride,179.5f+174*sinf(a),179.5f-174*cosf(a),0,0,1.3f,200);
        }
    }
}
