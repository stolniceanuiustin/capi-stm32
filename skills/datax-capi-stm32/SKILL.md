---
name: datax-capi-stm32
description: Build an application on an STM32 NUCLEO board with CAPI and no-OS-click, live, for the EVAL-CN0414-ARDZ (AD4111 / AD717x ADC) on its Arduino header, mainly serving the voltages over IIO (libiio) so they show in iio_info, iio_attr or Scopy. Use whenever the user wants to run, build, flash or change something on an STM32 Nucleo (H563ZI, F756ZG, F767ZI, H753ZI) under CAPI, wants AD4111 / CN0414 voltages, or mentions STM32 with libiio, IIO or Scopy.
---

# DataX CAPI on STM32 NUCLEO: the CN0414 (AD4111), built live

The user asks for something; you **write the application yourself, from scratch**, build it,
flash it and show it working. No finished code ships with this skill: `references/README.md` has the
build-file layout, what works, and what does not; read it before writing anything.
Hardware steps are the user's: say exactly what to do (cable, jumper, board), one step at a
time, and wait for them to confirm.

## Step 1: ask (two questions, then go)

Ask both in one message, with a short answer for each so a beginner can just pick:

1. **Which board?** NUCLEO-F756ZG, NUCLEO-F767ZI, NUCLEO-H563ZI or NUCLEO-H753ZI.
   If unsure, run `ls /dev/serial/by-id` and `lsusb` and say what you see; the board name is
   printed on the Nucleo's PCB. Use the table in `references/README.md` for what is known to work.
2. **What should it do?** Offer, as hints, not a menu to be limited to:
   - **Stream the voltages over IIO**, the default: all eight inputs (VIN0..VIN7) as an IIO
     device, readable live with `iio_info`/`iio_attr` and viewable in Scopy.
   - **Print the voltages once a second** on the serial console (no IIO).
   - **Only some channels**, a different input range, a different sample rate, averaging,
     or the reference and temperature check channels as well.
   - **Something with the board's LED or button** together with the readings.
   - Anything else the user describes.

If the user already said both, do not ask again. Do not ask which ADC is fitted: the CN0414 carries
an AD4111 and the firmware reads its ID. Do not offer a board the table marks as not working
without saying why.

## Step 2: find the setup, fail if it is not there

Run the checker with the board's preset name. It searches this computer (nothing is assumed:
workspace, toolchain, STM32CubeMX, firmware package, OpenOCD, libiio client, the ST-LINK port)
and prints `OK` or `MISSING <what>: <how to fix>`:

```bash
bash <this skill's folder>/scripts/check-setup.sh nucleo-f756zg
```

- **Any `MISSING` line: stop.** Show the user those lines, tell them what to install or clone,
  and wait. Do not install, clone, download or work around anything yourself, and do not go on
  to write code.
- With no `MISSING`, use the `EXPORT` lines it prints (`PATH`, `CAPI_WORKSPACE`, `CAPI_DIR`,
  `OPENOCD_PATH`, `IIO_PORT`) in every build, flash and read command, as shell exports.
- Only code from the repos is used: `capi`, `capi-stm32`, `no-OS-click` (branch `feature/iio`)
  and the CAPI port of libiio. Never rely on, or leave behind, local edits to them: if
  `git status` of one of them shows modified files, tell the user. The application you write goes
  in a **new folder**, `<workspace>/no-OS-click/examples/<app>/` (the CMake uses `../../drivers`
  and `../../util`).
- Wiring, asked of the user: the CN0414 sits on the Nucleo's **Arduino header**, jumpers seated
  and powered. Firmware pins: SPI1 SCK D13, MISO D12, MOSI D11, **CS = D10 (PD14)**.

## Step 3: write, build, flash

Write the files `references/README.md` lists, in the new `examples/<app>/` folder, for the user's board and goal.
Then:

```bash
cd <workspace>/no-OS-click/examples/<app>
cmake --preset <board> -DOPENOCD_PATH=<openocd>
cmake --build build-stm32/<board> --target flash
```

`<openocd>` is the `OPENOCD_PATH` the checker printed (for the H563ZI it must be ST's fork).
Success ends with `Verified OK`. When the build fails, fix **your** code; do not edit the
drivers or capi-stm32.

## Step 4: show it working

Read it (`references/README.md`, "Reading it"). With nothing wired to the inputs, all of VIN0..VIN7
read about 2.5 V (mid-scale): say so, it is not a measurement. Suggest the user apply a known
voltage to one input and read that channel again, and report what was seen, not what was
expected.

If the result is `IIO context has 0 devices`, the AD4111 did not answer: have the user check the
jumpers, the power and the seating of the CN0414 first (that was the cause the one time it
happened), before any code change.

## Step 5: how to view the data (always end with this)

- **Terminal, on the Pi:** the commands in "Reading it", repeated, or
  `watch -n1 "iio_attr -u serial:<port>,115200,8n1 -c ad4111 voltage0 raw"`.
- **Scopy, on the user's PC** (not tested yet: say so, and ask what they see):
  1. Plug the Nucleo's ST-LINK USB cable into the PC and close any serial terminal on it.
  2. Find the port: Windows `COMx` (Device Manager, "STMicroelectronics STLink Virtual COM
     Port"), Linux `/dev/ttyACM*`.
  3. In Scopy add a device with the URI `serial:COM5,115200,8n1` (or
     `serial:/dev/ttyACM0,115200,8n1`) and connect. This needs a Scopy built on libiio 1.x with
     the serial backend.
  4. Without a buffer (the default app is attribute-only) the oscilloscope-style ADC plugin may
     not list the device: use the **Debug / IIO Explorer** to read each channel's `raw`, or the
     **Data Logger** to watch values over time. With a streaming app (see `references/streaming.md`)
     the ADC plugin can capture it. Voltage in mV = (raw + offset) x scale.
  5. If Scopy cannot open the URI, run `iio_info -u serial:<port>,115200,8n1` first: if that works
     the firmware is fine and the problem is Scopy's libiio.
