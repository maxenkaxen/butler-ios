#ifndef CHARM_LINK_H
#define CHARM_LINK_H
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#define SPEECH  "722beb1a-9e7e-49ba-b2a7-a321f35fc2ca"
#define REPLY   "35b18649-1a6e-40f6-823c-3f0c66019835"

typedef enum { SCANNING_PHONE, COMPARE_CODE, TAP_CODE, REVERSE_ERROR,
               SEARCHING, READY, PAIR_PHONE, LINK_FAILED, SENT, HEARD, ANSWER, PHONE_ERROR } LinkEvent;
typedef void (*LinkCallback)(LinkEvent event, const char *text);

bool link_open(LinkCallback callback);
void link_find_phone(void);
void link_close(void);
bool link_send(const uint8_t *packet, size_t length);
unsigned link_mtu(void);
void link_tick(double now);
#endif
