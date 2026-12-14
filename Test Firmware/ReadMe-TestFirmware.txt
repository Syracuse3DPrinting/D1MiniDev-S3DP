Test Firmware is ESPHome with no internet connectivity. 

This tests full functionality of the module without needing to be connected to your Home Assistant instance. 

To use this firmware:

Use ESPHome Web Flasher https://web.esphome.io/

-or-

Download ESPHome Flasher https://github.com/esphome/esphome-flasher/releases (no longer maintained)

Plug in ESP8266 via USB. Select COM port. Select firmware QC file (d1minidev1_qc_test_02192024.bin). 

Once install is complete log window should display button press changes and temperature readings. 

LED should cycle colors in a test pattern. 

D1MiniDev QC Test.yaml is the configuration for this firmware. The .bin file was built in February 2024 from the earlier FastLED version of it. The current version builds on current ESPHome releases and drives the LED with NeoPixelBus.
