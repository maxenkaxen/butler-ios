#ifndef CHARM_FLOCK_H
#define CHARM_FLOCK_H
#include <stdint.h>
#define SIDE 360
/* Bild i ARGB. Alla övergångar utom förfluten tid är mellan noll och ett. */
void flock_draw(uint32_t *pixels, int stride, float time, float energy,
                float gathering, float compact, float progress, int period);
#endif
