# NFC reader for Home Assistant

A combination of a NFC tag reader for a ESP32, and Home and Music Assistant automation creation script to match up all your tags with album IDs.

Combined they allow you to setup a way for you to scan a NFC tag (eg a NFC sticker hidden in a CD case) on the reader, then magically that album plays on some nearby speakers. 

[Video Demo](https://i.imgur.com/BuXSYg2.mp4)

![image](images/playing.jpeg)

## Why does this exist?

I spent forever looking for a HA solution to automagically play my CDs when scanned, at best I could only find bits and pieces of mostly outdated or unsupported code. Then took even longer learning how to use ESP32s and writing out all the automation to have it working well. 

If you're dumb like me and would like to skip all that pesky effort, these files and guide will hopefully help.

## NFC Tag Reader

### What you'll need

- ESP32 (i used a c3 oled, i assume other similar ones are fine)
- PN532 NFC module and at least 4 wires (should come with some)
- NFC sticker tags
- Soldering iron (I have 0 skill and managed this, I believe in you)
- Non-metal phone stand for CD case display (optional)

(Each only a few $ on Aliexpress)    

### Steps

0. Clone this repo
1. Install the [esphome](https://esphome.io/guides/installing_esphome/) cli tool.
2. Update the `nfc-reader.yaml` file with your Wifi Details and then run `esphome run nfc-reader.yaml`
3. This will generate a bunch of files and might take a hot minute to compile. The important one is `firmware.factory.bin` found in the subfolder `.esphome/build/nfc-reader/.pioenvs/nfc-reader/`
4. Visit https://web.esphome.io/ , plug in your ESP32, click connect and select it. Then click `install` and choose that `firmware.factory.bin` file. 
5. Now we do some minor wiring. Unplug from your usb so theres no power. On the PN532 flick the little `1 switch` to the `on` position to put it into I2C mode and solder them up together like so:       
(The image is a guide only, please refer to the actual markings on your actual hardware)

![image](images/wiring.png)

You'll know it's good if both chips light up and stay lit when connected to usb power. 
If the NFC reader LED doesnt come on or stay lit, you've not done a good enough job on the soldering, give it more love.

6. Add the ESP to your Home Assistant (it should show up automatically) and scan some tags. They'll show in Home Assistant under Settings > Tags. 
7. As you scan them, assuming you're intending to do music matching next. Name each one the album name. 

When you're done, restart or quick reload Home Assistant for the tag list to save to file. We need that file updated for the next section.  

## Home/Music Assistant automation

### What you'll need

- Home Assistant and Music Assistant setup
- A smart speaker of some description
- A way to run a shell script. Linux, or probably Mac (untested) and WSL on Windows (untested). 

### Steps

1. Clone the repo or download the `match_album.sh` script and `play-template.yaml` files. Make the script executable. 
2. In HA. Create an automation and save it (blank is fine), go back into it and note the id number from the url bar for step 5. 
3. Create and note an API token for both [Home Assistant](https://developers.home-assistant.io/docs/auth_api/#long-lived-access-token) and [Music Assistant](https://www.music-assistant.io/api/). 
4. Update `play-template.yaml` with the `entity_id` of your target media player.
5. Update the top section of `match_album.sh` with your server details. 
6. Run the `match_album.sh` script :)

They'll be some dependancies you might get an error about, install whatever you're missing and try again if so.      
What that script will do is pull out a list of all your NFC tags from HA. Match the tag names with album names from MA. Generates a completed automation yaml with those matches. And finally updates the Automation with that built yaml. 

If any don't match, they'll be listed in the file `nomatch.log`. Rename those tags with a more accurate album name, restart or quick reload HA, and then rerun the script to get em. 
