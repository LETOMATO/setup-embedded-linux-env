# Embedded Linux Development Environment Setup Manual

本文对应 `setup-embedded-linux-env.sh` v2.1.0。脚本当前支持 Ubuntu 20.04、22.04、24.04；Ubuntu 26.04 尚未纳入适配列表。请在目标 Ubuntu 主机上执行，不能在 macOS 终端直接运行。

## 1. 功能概览

脚本可安装嵌入式 Linux 开发常用主机工具：

- 基础编译、构建、调试与 Python 工具。
- ARM、ARM64、RISC-V 交叉编译器（具体可用性取决于 Ubuntu 版本和软件源）。
- 可选 ARM 官方工具链（ARM/ARM64）。
- QEMU、U-Boot/设备树工具、Yocto 主机依赖、串口调试工具。
- 可选 ROS Noetic/Foxy/Humble/Jazzy。
- apt 软件源备份、阶段完成标记、状态查看与 apt 配置恢复。
- 默认检查国外站点；检查失败时探测若干中国 Ubuntu 镜像，并临时替换 Ubuntu apt 源。退出时恢复原 apt 配置。

安装 ROS 前，脚本会检查 `/opt/ros`：若存在唯一且与请求一致的发行版，则跳过 ROS 安装；若发行版不匹配或检测到多个目录，则停止并提示人工检查。默认 ROS 选项为 `no`，因此默认运行不会安装 ROS。

## 2. 前置条件

- Ubuntu 20.04、22.04 或 24.04。
- root 权限（通常通过 `sudo`）。
- 可用的 apt 软件源和网络；即使 Ubuntu 镜像可用，ROS、GitHub 或 Arm 下载站点仍可能不可达。
- 建议预留充足磁盘空间；全装会安装多套工具链、QEMU 和 Yocto 依赖。

## 3. 安装与运行

将脚本放到 Ubuntu 主机后：

```bash
chmod +x setup-embedded-linux-env.sh
sudo ./setup-embedded-linux-env.sh --dry-run
sudo ./setup-embedded-linux-env.sh
```

第一条授予脚本可执行权限。第二条预览主要操作。第三条按默认设置安装。`--dry-run` 不会执行安装或实际切换镜像；它也不能保证列出 apt 最终解决的全部依赖变化。

也可以不设置可执行权限，直接运行：

```bash
sudo bash setup-embedded-linux-env.sh
```

## 4. 默认行为

无选项运行相当于：

```bash
sudo ./setup-embedded-linux-env.sh --arch all --with-qemu --with-yocto-deps --with-uboot-tools --with-ros no --mirror auto
```

- `--arch all`：尝试安装 ARM、ARM64、RISC-V 交叉编译工具链。Ubuntu 20.04 不支持脚本所请求的 RISC-V 包，会停止并提示。
- 默认安装 QEMU、U-Boot/设备树工具、Yocto 依赖和串口调试工具。
- 默认不安装 ROS。
- `--mirror auto`：先测试国外站点；不可达时探测候选国内镜像。临时 apt 源在脚本退出时恢复。

## 5. 参数说明

| 参数 | 作用 |
|---|---|
| `--arch all` | 安装所有脚本支持的交叉工具链（默认）。 |
| `--arch native` | 跳过交叉编译工具链，只准备本机开发工具。 |
| `--arch arm` | 只请求 ARM 32 位工具链。 |
| `--arch arm64` | 只请求 ARM64 工具链。 |
| `--arch riscv` | 只请求 RISC-V 工具链；Focal 不支持。 |
| `--arch arm,arm64` | 以逗号组合多个目标架构。 |
| `--toolchain-source apt` | 从 Ubuntu apt 源安装工具链（默认）。 |
| `--toolchain-source arm-official` | 下载 Arm 官方 ARM/ARM64 工具链；不支持 RISC-V。 |
| `--with-qemu` / `--no-qemu` | 启用/跳过 QEMU 安装。 |
| `--with-yocto-deps` / `--no-yocto-deps` | 启用/跳过 Yocto 主机依赖。 |
| `--with-uboot-tools` / `--no-uboot-tools` | 启用/跳过 U-Boot 与设备树工具。 |
| `--with-ros no` | 不安装 ROS（默认）。 |
| `--with-ros auto` | 按系统选择 Focal→Foxy、Jammy→Humble、Noble→Jazzy。 |
| `--with-ros foxy\|humble\|jazzy\|noetic` | 指定 ROS 发行版；脚本会检查 Ubuntu 版本组合。 |
| `--mirror auto` | 自动检查国外源，并在需要时临时尝试国内 Ubuntu 镜像（默认）。 |
| `--mirror never` | 不做镜像回退，直接使用机器现有 apt 源。 |
| `--dry-run` | 预览，不安装软件、不创建备份或临时源。 |
| `--force` | 忽略阶段完成标记，重新执行阶段。 |
| `--status` | 显示系统版本及一组开发工具命令是否存在。 |
| `--restore` | 恢复最近一次备份中的 apt 配置文件。 |
| `--help` | 显示内置帮助。 |

## 6. 常用安装示例

只准备本机开发环境，跳过交叉链和 QEMU：

```bash
sudo ./setup-embedded-linux-env.sh --arch native --no-qemu
```

安装 ARM 与 ARM64 工具链，不装 Yocto 依赖：

```bash
sudo ./setup-embedded-linux-env.sh --arch arm,arm64 --no-yocto-deps
```

安装 ARM64 开发工具并自动安装匹配的 ROS 2：

```bash
sudo ./setup-embedded-linux-env.sh --arch arm64 --with-ros auto
```

Ubuntu 24.04 上只安装 RISC-V 交叉工具链：

```bash
sudo ./setup-embedded-linux-env.sh --arch riscv --no-qemu --no-yocto-deps
```

使用 Arm 官方工具链：

```bash
sudo ./setup-embedded-linux-env.sh --arch arm,arm64 --toolchain-source arm-official
```

## 7. 检查状态与日志

查看脚本能检测到的工具：

```bash
sudo ./setup-embedded-linux-env.sh --status
```

`--status` 只检查有限的一组命令，不等同于完整验收。单独检查 QEMU：

```bash
qemu-system-aarch64 --version
qemu-system-arm --version
qemu-system-aarch64 -machine help
```

日志保存在：

```text
/var/log/embed-env/setup-时间戳.log
```

apt 备份保存在 `/var/backups/embed-env/时间戳/apt/`，阶段标记写入 `/var/lib/embed-env/setup.state`。阶段标记用于重跑时跳过已完成阶段；修改参数或需要重新跑某阶段时可使用 `--force`。

## 8. 镜像回退和代理

镜像回退只替换 Ubuntu 官方 apt 源，不会代理 ROS 仓库、GitHub 或 Arm 下载。它会尝试若干国内镜像的 `InRelease` 文件；全部失败时脚本会停止。若系统网络依赖代理，确保 `curl` 和 `apt` 可通过代理访问目标地址。

若看到 `403 Forbidden`、超时或 `apt-get update` 错误：

1. 检查代理变量和网络连通性。
2. 查看脚本打印的 `Selected reachable mirror`，确认选择的镜像是否适用于当前网络。
3. 检查 `/etc/apt/sources.list` 和 `/etc/apt/sources.list.d/` 是否有重复或无效的软件源。
4. 网络恢复后重跑脚本；脚本会再次备份当前 apt 配置。

Ubuntu apt 镜像可用不代表 Docker Hub、ROS 或 Arm 下载站点也可用。

## 9. 恢复 apt 配置

脚本在正式安装前备份 apt 配置。需要恢复最近一次备份时：

```bash
sudo ./setup-embedded-linux-env.sh --restore
```

此操作恢复 apt 配置并运行 `apt-get update`，**不会卸载已经安装的软件包**。备份后的新增源文件可能被最近一次备份目录覆盖；恢复前建议自行留存需要保留的第三方源配置。

## 10. ROS 与现有安装

默认不安装 ROS。指定 `--with-ros auto` 或发行版后，脚本先检查 `/opt/ros`：如果唯一已安装发行版与请求一致，会跳过 ROS 安装；如果不一致或检测到多个 ROS 目录，会报错停止，避免自动混装。检查方式：

```bash
ls -la /opt/ros
```

脚本当前组合为 Focal 对应 Noetic/Foxy、Jammy 对应 Humble、Noble 对应 Jazzy。该检查基于 `/opt/ros/<distro>` 目录；通过其他位置或容器安装的 ROS 不会被识别。

## 11. 当前限制

- 仅支持 Ubuntu 20.04、22.04、24.04；26.04 尚未适配。
- 不是完整系统镜像备份工具；不会打包用户主目录、内核或整个系统。
- `--restore` 只处理 apt 源配置，不回滚软件包安装、PATH 文件、locale 或用户组变更。
- `--dry-run` 是操作预览，不保证完整模拟 apt 依赖解析。
- `--status` 检查有限，不会逐项验证所有包或编译器能否正常工作。
- 串口工具阶段可能把执行脚本的用户加入 `dialout` 组；重新登录后组权限才会生效。
