#ifndef CONTEST_SERVICE_H
#define CONTEST_SERVICE_H

#include "lwip/udp.h"

/* 在已绑定 5000 端口的 UDP 控制块上注册接收回调。 */
int contest_service_init(struct udp_pcb *pcb);

/* 每轮主循环调用一次，避免在中断或接收回调中处理图像。 */
void contest_service_poll(void);

#endif
