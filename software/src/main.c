#include "xparameters.h"
#include "sleep.h"
#include "xil_printf.h"
#include "xiltimer.h"
#include "xinterrupt_wrap.h"
#include "gem_diagnostics.h"

#include "netif/xadapter.h"
#include "lwip/init.h"
#include "lwip/udp.h"
#include "lwip/etharp.h"
#include "lwip/ip4_frag.h"
#include "lwip/priv/tcp_priv.h"
#include "contest_service.h"

#define UDP_PORT 5000
#define DIAG_PERIOD ((XTime)2 * (COUNTS_PER_SECOND))

static struct netif board_netif;
static struct udp_pcb *udp_server;

static unsigned char mac_addr[6] = {0x02, 0x00, 0x00, 0x00, 0x00, 0x01};

static volatile u32 timer_ticks = 0;

// 每 50 ms 只记录一次节拍。
static void timer_handler(void *ref, u32 event)
{
    (void)ref;
    (void)event;

    timer_ticks++;
}

static int udp_server_init(void)
{
    udp_server = udp_new();

    if (udp_server == NULL) {
        return -1;
    }

    if (udp_bind(udp_server, IP_ADDR_ANY, UDP_PORT) != ERR_OK) {
        udp_remove(udp_server);
        udp_server = NULL;

        return -2;
    }

    if (contest_service_init(udp_server) != 0) {
        return -3;
    }

    return 0;
}

int main(void)
{
    ip_addr_t ip;
    ip_addr_t mask;
    ip_addr_t gateway;

    xil_printf("\r\n");
    xil_printf("Defect Detection Network\r\n");

    IP4_ADDR(&ip, 192, 168, 1, 10);
    IP4_ADDR(&mask, 255, 255, 255, 0);
    IP4_ADDR(&gateway, 0, 0, 0, 0);

    XTimer_SetInterval(50);
    XTimer_SetHandler(timer_handler, NULL, XINTERRUPT_DEFAULT_PRIORITY);

    lwip_init();

    xil_printf("Initializing GEM0...\r\n");
    gem_diag_print_clock("before xemac_add");

    if (xemac_add(&board_netif, &ip, &mask, &gateway, mac_addr, XPAR_XEMACPS_0_BASEADDR) == NULL) {
        xil_printf("ERROR: xemac_add failed\r\n");
        return -1;
    }

    netif_set_default(&board_netif);
    netif_set_up(&board_netif);

    xil_printf("IP: 192.168.1.10\r\n");

    if (udp_server_init() != 0) {
        xil_printf("ERROR: UDP init failed\r\n");
        return -2;
    }

    xil_printf("UDP server listening on 5000\r\n");

    /* 若 PHY 初始化跳过延时，在此启动全局计时器。 */
    usleep(1);
    gem_diag_report(&board_netif, 0, timer_ticks);

    XTime last_diag;
    XTime_GetTime(&last_diag);
    u32 input_frames = 0;
    u32 last_tick = timer_ticks;

    while (1) {
        input_frames += (u32)xemacif_input(&board_netif);
        contest_service_poll();

        // 逐个处理积压的节拍，TCP 每 250 ms 执行一次，其余任务每秒执行一次。
        while (last_tick != timer_ticks) {
            last_tick++;

            if (last_tick % 5U == 0) {
                tcp_tmr();
            }

            if (last_tick % 20U == 0) {
                etharp_tmr();
                ip_reass_tmr();
                eth_link_detect(&board_netif);
            }
        }

        XTime now;
        XTime_GetTime(&now);
        if (now - last_diag >= DIAG_PERIOD) {
            last_diag = now;
            gem_diag_report(&board_netif, input_frames, timer_ticks);
        }
    }
}
