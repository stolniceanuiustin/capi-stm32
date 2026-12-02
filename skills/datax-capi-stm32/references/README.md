# STM32 + CN0414 apps: how to generate them

Nothing here is shipped as code. Write the files from this page, for the board and goal the
user chose. The folder goes in `no-OS-click/examples/<app>/` (the CMake uses `../../drivers` and
`../../util`) and holds `CMakeLists.txt  CMakePresets.json  module.yml  project.conf  .gitignore
src/main.c`. Start the C and CMake files with the ADI header, `Copyright (c) 2026 Analog
Devices, Inc.` and `SPDX-License-Identifier: BSD-3-Clause`.

## Boards: what works

| Board | Preset / `TARGET` | OpenOCD | Status with the CN0414 |
|---|---|---|---|
| NUCLEO-F756ZG | `nucleo-f756zg` / `stm32f756` | any OpenOCD with the ST-LINK driver | **Run on hardware 2026-12-02**: the from-scratch app built, flashed (`Verified OK`) and `iio_info` listed `ad4111` with 8 channels |
| NUCLEO-H563ZI | `nucleo-h563zi` / `stm32h563` | ST's fork (github.com/STMicroelectronics/OpenOCD): upstream and ADI's cannot flash an H5 | Ran on hardware earlier (older example, 8 channels). The from-scratch app **builds**; not flashed |
| NUCLEO-F767ZI | `nucleo-f767zi` / `stm32f767` | any OpenOCD with the ST-LINK driver | Same Arduino pins as the F756ZG. The from-scratch app **builds**; not flashed |
| NUCLEO-H753ZI | `nucleo-h753zi` / `stm32h753` | any OpenOCD with the ST-LINK driver | Its BSP has **no `ARD_D10_GPIO_PIN` and no `bsp_ard_d10`**: the code below does not compile there. Only the native NSS pin is available. Do not promise it works; offer to add a D10 chip-select to the BSP in the app, and say it is untried |

Each build needs the matching STM32Cube firmware package installed for STM32CubeMX (the checker verifies it); CubeMX generates the board's project during `cmake --preset`.

## CMakeLists.txt

Order matters. `<app>` is the project and target name.

```cmake
cmake_minimum_required(VERSION 3.27)
if(NOT DEFINED CAPI_DIR)
    if(NOT DEFINED ENV{CAPI_DIR})
        message(FATAL_ERROR "CAPI_DIR not set")
    endif()
    set(CAPI_DIR "$ENV{CAPI_DIR}")
endif()
include("${CAPI_DIR}/sdk/cmake/capi_create_application.cmake")
capi_resolve_platform()               # before project(): CMake reads the toolchain file there
project(<app> LANGUAGES C ASM)        # a literal call, not in a macro

get_filename_component(DRIVERS "${CMAKE_CURRENT_SOURCE_DIR}/../../drivers" ABSOLUTE)
get_filename_component(UTIL    "${CMAKE_CURRENT_SOURCE_DIR}/../../util"    ABSOLUTE)
set(AD717X "${DRIVERS}/adc/ad717x")
file(GLOB DRV_SRCS CONFIGURE_DEPENDS "${AD717X}/*.c" "${AD717X}/iio/*.c")  # drop iio/*.c for a console-only app
file(GLOB UTIL_SRCS CONFIGURE_DEPENDS "${UTIL}/src/*.c")

capi_create_application(<app> SOURCES src/main.c ${DRV_SRCS} ${UTIL_SRCS})
target_include_directories(<app> PRIVATE "${UTIL}/include" "${AD717X}" "${AD717X}/iio")

add_subdirectory("${LIBIIO_DIR}" "${CMAKE_BINARY_DIR}/libiio")   # IIO apps only
target_link_libraries(<app> PRIVATE libiio::capi)
```

## module.yml, project.conf, .gitignore, CMakePresets.json

```yaml
name: <app>
type: application
version: "0.9.0"
description: "<one line>"
capi_version_requirement: ">=0.9.0"
depends:
  platform:
    stm32: {git: "https://github.com/analogdevicesinc/capi-stm32.git", checkout: main}
  packages:                     # IIO apps only; it gives LIBIIO_DIR
    - libiio: {version: ">=1.0.0", git: "https://github.com/CioRadu1/libiio.git", checkout: capi-port-without-capi-value, subdir: capi}
```

`project.conf`: `CONFIG_UART=y`, `CONFIG_SPI=y`, `CONFIG_GPIO=y`. `.gitignore`: `build/`,
`build-*/`, `capi.lock.yml`. `CMakePresets.json`: version 7, `cmakeMinimumRequired` 3.27, one
configure preset per board in the table, generator `Ninja`, `binaryDir`
`${sourceDir}/build-stm32/<board>`, and in `cacheVariables` `PLATFORM=stm32`, `BOARD=<board>`,
`TARGET=<from the table>`, **`USE_VENDOR_TOOLCHAIN=OFF`** (builds with the `arm-none-eabi-gcc` the checker found; `ON` would need STM32CubeIDE).

## src/main.c: what works

Includes: `capi_platform.h capi_uart.h capi_spi.h capi_gpio.h parameters.h` (the board's BSP:
`bsp_uart_cfg`, `bsp_spi_cfg`, `bsp_gpiod_cfg`, `bsp_ard_d10`), `ad717x.h`, `ad411x_regs.h`
(defines `ad4111_regs[]`: include it in **one** .c file only), `no_os_util.h`, and for IIO
`iiod_uart.h` + `iio_ad717x.h`. For a console app also `capi_time.h` and `<stdio.h>`.

The facts that matter (each was needed for it to work):

1. `capi_platform_init();` first, then `capi_uart_init(&uart, &bsp_uart_cfg);`.
2. **IIO app: do not call `capi_stdio_init()` and never `printf`.** The UART carries the IIO
   protocol; text on it corrupts the client's session. **Console app: call `capi_stdio_init(uart)`
   first and use `\r\n`**; then the console is the ST-LINK port, readable with
   `cat` after `stty 115200 raw -echo`.
3. SPI: `capi_spi_init(&spi, &bsp_spi_cfg)`. The device: `.max_speed_hz = 1000000`,
   `.mode = CAPI_SPI_MODE_3` (AD717x needs mode 3), `.controller = spi`.
4. Chip select is **D10 as a GPIO**: `capi_gpio_port_init(&port, &bsp_gpiod_cfg)`, then
   `bsp_ard_d10.port_handle = port;` and in the SPI device `.cs_gpio = &bsp_ard_d10`,
   `.cs_gpio_num = 1`. Do **not** set `.native_cs` on these boards.
5. Driver init (`ad717x_init_param`): `.active_device = ID_AD4111`, `.regs = ad4111_regs`,
   `.num_regs = NO_OS_ARRAY_SIZE(ad4111_regs)`, `.ref_en = true`, `.num_setups = 1`,
   `.setups[0] = {.bi_unipolar = true, .input_buff = true, .ref_source = INTERNAL_REF}`,
   `.filter_configuration[0].odr = sps_1007`, `.mode = CONTINUOUS`, `.num_channels = 8`, and for
   each `ch` in 0..7:
   `.chan_map[ch] = {.channel_enable = false, .analog_inputs.analog_input_pairs = (enum ad717x_analog_input_pairs)(VIN0_VINCOM + 0x20 * ch)}`.
   `channel_enable = false` matters: the IIO read enables one channel per conversion; with all
   enabled the reads come back wrong. Extra check channels: indexes 8 and 9 with
   `analog_input_pairs = REFERENCE` and `TEMPERATURE_SENSOR` (`num_channels = 10`).
   `AD717X_Init(&dev, param)`; on failure leave the device out and still serve (step 7).
6. IIO: `static struct iio_ad717x iio; iio_ad717x_register(&iio, dev, 2500);` (2500 = the
   internal 2.5 V reference in mV). `iio` and `dev` must stay alive (static or heap, not stack of a
   function that returns). Channels come out as `voltage0`.. (scale in mV; the AD4111's current
   inputs would be `current<n>`).
7. **Last line: `return iiod_uart_run(uart, NULL);`**. It does not return. If the AD4111 did not
   answer, still call it: the client then sees an empty context (0 devices), which is how a
   missing or unpowered CN0414 shows itself. `idle` (second argument) is for your own short
   work (e.g. blinking an LED); it must not block or use the UART.
8. Wrong-ID check: an `AD717X_ReadRegister(&probe, AD717X_ID_REG)` that reads `0x0000` means the
   chip is not answering (MISO low); an AD4111/AD4112/AD4114/AD7173-8 reads `0x30Dx`. A
   console app should print the ID once.

Voltage from a raw code: mV = (raw - 8388608) x 2500 / 2^23 (VINCOM-referenced inputs, bipolar,
24-bit offset binary); the IIO channel exposes it as `offset` (-8388608) and `scale` (0.00298 mV).

## What does not work (seen)

- A `arm-none-eabi-gcc` whose newlib lacks `PRIu64` (the Debian/Ubuntu package): the build stops
  with `expected ')' before 'PRIu64'`. The checker rejects such a compiler.
- libiio 0.26 clients: they cannot open the firmware's context. Use libiio 1.x.
- `serial:/dev/serial/by-id/*...` in a URI (globs are not expanded): resolve with `readlink -f`.
- Another board's port: the Nucleo's is the `usb-STMicroelectronics_STM32_STLink_*-if02` port,
  often not `/dev/ttyACM0`.
- Editing the drivers or capi-stm32 to get past an error: do not; fix the application.

## Reading it

```bash
P=$IIO_PORT      # from the checker; else: readlink -f /dev/serial/by-id/*STLink*-if02
iio_info -u serial:$P,115200,8n1                              # device ad4111, voltage0..voltage7
iio_attr -u serial:$P,115200,8n1 -c ad4111 voltage0 raw       # one reading
```

Right after a flash, wait two seconds or press the black RESET button.

## Healthy output

`IIO context has 1 devices:  iio:device0: ad4111  8 channels found` (10 with the check channels),
each with `offset`, `raw` and `scale`. With open inputs: raw near 9.23 million, about 2.5 V.
