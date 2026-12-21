#ifndef CHARM_LINK_H
#define CHARM_LINK_H
#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#define SPEECH  "722beb1a-9e7e-49ba-b2a7-a321f35fc2ca"
#define REPLY   "35b18649-1a6e-40f6-823c-3f0c66019835"

typedef enum { ACCESS_CODE, NOTICE, PROPOSAL, PHONE_ONLY, SCANNING_PHONE, COMPARE_CODE, TAP_CODE, REVERSE_ERROR,
               SEARCHING, READY, PAIR_PHONE, LINK_FAILED, SENT, HEARD, ANSWER, PHONE_ERROR, MEASURE, PHONE_NOTICE, BOT_LIST } LinkEvent;
static inline bool watch_message(char c) {
    return c=='T' || c=='S' || c=='F' || c=='A' || c=='B' || c=='C' || c=='V' || c=='H' || c=='N' || c=='L';
}
static inline LinkEvent watch_event(char c) {
    switch (c) {
        case 'T': return HEARD;
        case 'S': return ANSWER;
        case 'V': return ACCESS_CODE;
        case 'A': return NOTICE;
        case 'B': return PHONE_ONLY;
        case 'C': return PROPOSAL;
        case 'H': return MEASURE;
        case 'N': return PHONE_NOTICE;
        case 'L': return BOT_LIST;
        default: return PHONE_ERROR;
    }
}
typedef void (*LinkCallback)(LinkEvent event, const char *text);

bool link_open(LinkCallback callback);
void link_find_phone(void);
void link_close(void);
bool link_send(const uint8_t *packet, size_t length);
/* Sant medan ett paket väntar på kvittens. Då får inget annat skickas. */
bool link_busy(void);
/* Väcker telefonen. Ett misslyckat försök visas aldrig för Max. */
bool link_ping(void);
/* Som link_ping, men med valfritt innehåll. */
bool link_soft(const uint8_t *packet, size_t length);
unsigned link_mtu(void);
void link_tick(double now);
#endif
