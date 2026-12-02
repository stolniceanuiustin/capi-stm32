# Streaming the voltages over IIO (not yet run: try it, report what happens)

The default app is **attribute-only**: each `raw` read is a new single conversion, there is no
IIO buffer, so a client can poll but not capture a waveform. When the user asks to "stream", this
is the route; nothing below has been run, so say so and be ready to iterate.

Read these before writing code (they are in `capi/` of the libiio checkout the checker found):
`README.md`, `include/iio_capi_table.h` (a device built from a channel table: `read_scan`,
`read_scans`, `enable_buffer`, `read_raw`), `include/iio_capi_part.h`, `include/iio_capi_adc.h`,
`include/iiod_uart.h`, and the AD717x's own `drivers/adc/ad717x/iio/iio_ad717x.c` in no-OS-click as
the attribute-only reference to copy the channel and attribute handling from.

Plan:
1. Write your own IIO device (a table, `iio_capi_table.h`) for the AD4111 in the app's `main.c`
   with `voltage0..7` as input channels: signed 32-bit scans are the simplest; keep
   `raw`/`scale`/`offset` working in `read_raw` too.
2. Give it `enable_buffer` (set the AD4111 to continuous conversion on the chosen channels) and
   `read_scan` (read the data register of the next conversion, return one value per channel in
   the mask). The AD717x driver is `AD717X_ReadRegister(dev, AD717X_DATA_REG)` or
   `AD717X_WaitForReady()` then read.
3. The sample rate is set by the filter `odr` (`sps_1007` here). With several channels enabled
   the AD4111 scans them in sequence, so the per-channel rate is the ODR divided by the number of
   channels: tell the user the real rate.
4. Receive on the UART should be interrupt driven for streaming (`iiod_uart.h`: polled receive
   can lose bytes). Check that the STM32 platform routes the UART interrupt to `capi_uart_isr()`
   before blaming the client.
5. Test with `iio_rwdev -u serial:<port>,115200,8n1 -b 64 -s 1000 ad4111` or Scopy's ADC plugin.
   Start at a low rate and one channel; raise it only when the stream is clean.

Report honestly: what rate was reached, what failed, and what was not tried.
