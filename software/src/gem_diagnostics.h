#ifndef GEM_DIAGNOSTICS_H
#define GEM_DIAGNOSTICS_H

#include "xil_types.h"
#include "lwip/netif.h"

void gem_diag_print_clock(const char *stage);
void gem_diag_report(const struct netif *netif, u32 input_frames, u32 ttc_ticks);

#endif
