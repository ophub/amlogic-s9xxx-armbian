# S905L3 CM211-1：UWE5621DS Wi-Fi 自动加载

适用于执行以下命令后能够正常使用 Wi-Fi 的 CM211-1：

```sh
sudo modprobe uwe5621_bsp_sdio sdio_host=d0070000.mmc
sudo modprobe sprdwl_ng
```

背景：[issue #3799](https://github.com/ophub/amlogic-s9xxx-armbian/issues/3799)
报告了相同的驱动加载现象，原设备为 UNT400G1。盒子型号不能单独用来判断无线芯片，
本配置仅针对使用 UWE5621DS 且上述命令有效的设备。

## 配置作用

- `rootfs/etc/modprobe.d/uwe5621.conf`：保存 SDIO 主机参数，并通过 `softdep` 声明先加载 BSP，再加载 Wi-Fi 驱动。
- `rootfs/etc/modules-load.d/uwe5621.conf`：开机加载这两个模块。

这是镜像中的驱动加载配置，不修改内核驱动或 DTB，也不修复驱动自身的 SDIO 自动匹配机制。
镜像使用的内核仍须提供这两个模块及相应固件。

## 集成到新镜像

打包时选择 `s905l3-cm211`。仓库根目录的 `rebuild` 会将本目录下的 `rootfs/`
自动复制到镜像根文件系统，无需修改打包脚本。选择其他 board 时不会包含本配置。

例如，在满足仓库构建要求的 Linux 环境中，准备好原版镜像后运行：

```sh
sudo ./rebuild -b s905l3-cm211 -k 6.18.y
```

## 应用到已安装的系统

把本目录的两个 `.conf` 文件复制到盒子上的对应路径：

```text
/etc/modprobe.d/uwe5621.conf
/etc/modules-load.d/uwe5621.conf
```

重启后验证（无线接口名不一定是 `wlan0`）：

```sh
lsmod | grep -E 'uwe5621_bsp_sdio|sprdwl_ng'
ip -brief link
journalctl -b -u systemd-modules-load --no-pager
```

预期两个模块均已加载，`ip -brief link` 能列出无线接口。Wi-Fi 连接仍由系统网络管理工具配置。
