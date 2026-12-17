"""Vitis 2025.2 脚本。使用空目录生成平台和裸机应用。"""

import os
from pathlib import Path
from shutil import copy2

import vitis

ROOT = Path(__file__).resolve().parents[2]
WORK = Path(os.environ.get("DEFECT_WS", ROOT / "build/vitis")).resolve()
XSA = Path(os.environ.get("DEFECT_XSA", ROOT / "build/vivado/soc_top.xsa")).resolve()
DOMAIN = "standalone_ps7_cortexa9_0"
REPO = ROOT / "sw_repo"
LWIP = REPO / "ThirdParty/sw_services/lwip220_v1_3"


def build(client):
    client.set_workspace(str(WORK))
    client.add_embedded_sw_repo(level="LOCAL", path=str(REPO))
    platform = client.create_platform_component(
        name="defect_platform", hw_design=str(XSA), cpu="ps7_cortexa9_0",
        os="standalone", domain_name=DOMAIN,
    )
    domain = platform.get_domain(name=DOMAIN)
    domain.set_lib(lib_name="lwip220", path=str(LWIP))
    domain.set_config("lib", "XILTIMER_en_interval_timer", "true", "xiltimer")
    domain.set_config("lib", "XILTIMER_tick_timer", "ps7_ttc_0", "xiltimer")
    platform.build()

    # 确认 BSP 采用了板级 PHY 和 GEM0 适配。
    phy = Path("src/lwip-2.2.0/contrib/ports/xilinx/netif/xemacpsif_physpeed.c")
    bsp = WORK / "defect_platform/ps7_cortexa9_0" / DOMAIN / "bsp"
    if (bsp / "libsrc/lwip220" / phy).read_bytes() != (LWIP / phy).read_bytes():
        raise RuntimeError("BSP PHY source differs from the supplied sw_repo")

    app = client.create_app_component(
        name="defect_app", platform=client.find_platform_in_repos("defect_platform"),
        domain=DOMAIN, template="empty_application",
    )
    dest = WORK / "defect_app/src"
    for folder in ("src", "config"):
        for src in (ROOT / "software" / folder).iterdir():
            if src.is_file():
                copy2(src, dest / src.name)
    app.build()
    elf = WORK / "defect_app/build/defect_app.elf"
    if not elf.is_file():
        raise RuntimeError(f"Missing output {elf}")
    print(elf)


if not XSA.is_file():
    raise FileNotFoundError(XSA)
if WORK.exists() and any(WORK.iterdir()):
    raise FileExistsError(f"Use an empty DEFECT_WS directory: {WORK}")
try:
    build(vitis.create_client())
finally:
    vitis.dispose()
