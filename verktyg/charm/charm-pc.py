"""Datorn låtsas vara Bluetooth-charmen, så att Butlern-appen kan provas innan någon hårdvara köps.

Körs på Windows med Bluetooth:   python verktyg\\charm\\charm-pc.py [--wav fil.wav]

Enter      = "håll in knappen": skickar provfrågan (WAV, 16 kHz mono 16 bit) i realtid
m + Enter  = spela in från datorns mikrofon tills du trycker Enter igen (kräver sounddevice)
q + Enter  = avsluta

Samma protokoll som en riktig ESP32-charm ska använda (se App/CharmAudio.swift):
  tal-egenskapen (notify):  0x01 = knappen in, 0x02 seq + IMA ADPCM, 0x03 = knappen ute
  svar-egenskapen (write):  "T" + vad telefonen hörde, "S" + Butlerns svar, "F" + fel
"""
import argparse
import asyncio
import sys
import time
import uuid
import wave
from pathlib import Path

from winrt.windows.devices.bluetooth import BluetoothAdapter, BluetoothError
from winrt.windows.devices.bluetooth.genericattributeprofile import (
    GattCharacteristicProperties,
    GattLocalCharacteristicParameters,
    GattProtectionLevel,
    GattServiceProvider,
    GattServiceProviderAdvertisingParameters,
    GattWriteOption,
)
from winrt.windows.storage.streams import DataWriter

SERVICE = uuid.UUID("9e7e836c-867c-4ee7-bfcf-eb08cbac4826")
SPEECH = uuid.UUID("722beb1a-9e7e-49ba-b2a7-a321f35fc2ca")
REPLY = uuid.UUID("35b18649-1a6e-40f6-823c-3f0c66019835")
RATE = 16_000

# --- IMA ADPCM (samma som CharmADPCM i appen) ---
STEPS = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45,
         50, 55, 60, 66, 73, 80, 88, 97, 107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307,
         337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066,
         2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899,
         15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794, 32767]
MOVES = [-1, -1, -1, -1, 2, 4, 6, 8, -1, -1, -1, -1, 2, 4, 6, 8]


def adpcm_encode(samples):
    """16-bitsprov -> IMA ADPCM, lågt halvbyte först. Börjar alltid från predictor 0, index 0."""
    pred, index, out, low = 0, 0, bytearray(), None
    for s in samples:
        step = STEPS[index]
        diff = s - pred
        nib = 0
        if diff < 0:
            nib, diff = 8, -diff
        delta = step >> 3
        if diff >= step: nib |= 4; diff -= step; delta += step
        if diff >= step >> 1: nib |= 2; diff -= step >> 1; delta += step >> 1
        if diff >= step >> 2: nib |= 1; delta += step >> 2
        pred = max(-32768, min(32767, pred - delta if nib & 8 else pred + delta))
        index = max(0, min(88, index + MOVES[nib]))
        if low is None:
            low = nib
        else:
            out.append(low | (nib << 4))
            low = None
    if low is not None:
        out.append(low)
    return bytes(out)


def read_wav(path):
    with wave.open(str(path)) as w:
        if w.getframerate() != RATE or w.getnchannels() != 1 or w.getsampwidth() != 2:
            sys.exit(f"{path} måste vara 16 kHz, mono, 16 bit (är {w.getframerate()} Hz, {w.getnchannels()} kanaler)")
        raw = w.readframes(w.getnframes())
    return [int.from_bytes(raw[i:i + 2], "little", signed=True) for i in range(0, len(raw), 2)]


def buffer_of(data: bytes):
    writer = DataWriter()
    writer.write_bytes(data)
    return writer.detach_buffer()


def bytes_of(buf) -> bytes:
    return bytes(buf)


class FakeCharm:
    def __init__(self):
        self.speech = None
        self.released = None
        self.loop = asyncio.get_running_loop()

    async def start(self):
        adapter = await BluetoothAdapter.get_default_async()
        if adapter is None or not adapter.is_peripheral_role_supported:
            sys.exit("Datorns Bluetooth kan inte låtsas vara en pryl (peripheral role saknas).")
        made = await GattServiceProvider.create_async(SERVICE)
        if made.error != BluetoothError.SUCCESS:
            sys.exit(f"Kunde inte skapa tjänsten: {made.error}")
        self.provider = made.service_provider

        p = GattLocalCharacteristicParameters()
        p.characteristic_properties = GattCharacteristicProperties.NOTIFY
        p.read_protection_level = GattProtectionLevel.PLAIN
        p.user_description = "tal"
        self.speech = (await self.provider.service.create_characteristic_async(SPEECH, p)).characteristic
        self.speech.add_subscribed_clients_changed(lambda c, _: self.later(self.clients_changed()))

        p = GattLocalCharacteristicParameters()
        p.characteristic_properties = GattCharacteristicProperties.WRITE
        p.write_protection_level = GattProtectionLevel.PLAIN
        p.user_description = "svar"
        reply = (await self.provider.service.create_characteristic_async(REPLY, p)).characteristic
        reply.add_write_requested(self.on_write)

        adv = GattServiceProviderAdvertisingParameters()
        adv.is_connectable = True
        adv.is_discoverable = True
        self.provider.start_advertising(adv)
        print("Charmen annonserar sig över Bluetooth. Öppna butlern://charm på telefonen och slå på \"Lyssna efter charmen\".")

    def later(self, coro):
        self.loop.call_soon_threadsafe(lambda: asyncio.ensure_future(coro))

    async def clients_changed(self):
        n = len(self.speech.subscribed_clients)
        print(f"[{stamp()}] {'Telefonen är ansluten och lyssnar' if n else 'Telefonen lyssnar inte längre'} ({n})")

    def on_write(self, _sender, args):
        deferral = args.get_deferral()

        async def handle():
            try:
                request = await args.get_request_async()
                data = bytes_of(request.value)
                if request.option == GattWriteOption.WRITE_WITH_RESPONSE:
                    request.respond()
                kind, text = chr(data[0]) if data else "?", data[1:].decode("utf-8", "replace")
                since = f"{time.monotonic() - self.released:4.1f} s efter släppt knapp" if self.released else ""
                label = {"T": "Telefonen hörde", "S": "Butlern svarade", "F": "FEL"}.get(kind, kind)
                print(f"[{stamp()}] {label} ({since}): {text}")
            finally:
                deferral.complete()

        self.later(handle())

    async def notify(self, packet: bytes):
        await self.speech.notify_value_async(buffer_of(packet))

    def room(self) -> int:
        sizes = [c.max_notification_size for c in self.speech.subscribed_clients]
        return max(20, min(sizes) if sizes else 20)

    async def talk(self, samples):
        if not self.speech.subscribed_clients:
            print("Telefonen är inte ansluten än. Är \"Lyssna efter charmen\" på i appen?")
            return
        adpcm = adpcm_encode(samples)
        chunk = self.room() - 2
        print(f"[{stamp()}] Knappen in: {len(samples) / RATE:.1f} s ljud, {len(adpcm)} byte, {chunk} byte per paket")
        self.released = None
        await self.notify(b"\x01")
        t0 = time.monotonic()
        for n, i in enumerate(range(0, len(adpcm), chunk)):
            await self.notify(bytes([0x02, n & 0xFF]) + adpcm[i:i + chunk])
            # I realtid, som när man pratar: 8000 byte ADPCM per sekund.
            ahead = t0 + (i + chunk) / 8000 - time.monotonic()
            if ahead > 0:
                await asyncio.sleep(ahead)
        await self.notify(b"\x03")
        self.released = time.monotonic()
        print(f"[{stamp()}] Knappen ute efter {self.released - t0:.1f} s. Väntar på telefonen ...")


def stamp():
    return time.strftime("%H:%M:%S")


def record_mic():
    try:
        import sounddevice as sd
    except ImportError:
        print("Mikrofonläget kräver:  python -m pip install sounddevice")
        return None
    chunks = []
    stream = sd.InputStream(samplerate=RATE, channels=1, dtype="int16", callback=lambda d, *_: chunks.append(d.copy()))
    with stream:
        input("Spelar in ... prata nu och tryck Enter när du är klar. ")
    return [int(x) for c in chunks for x in c[:, 0]]


async def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--wav", default=str(Path(__file__).with_name("provfraga.wav")))
    ap.add_argument("--auto", type=float, metavar="SEK", help="skicka provfrågan av sig själv var SEK:e sekund (ingen tangent behövs)")
    ap.add_argument("--minuter", type=float, default=30, help="hur länge --auto kör (standard 30)")
    args = ap.parse_args()
    question = read_wav(args.wav)
    charm = FakeCharm()
    await charm.start()
    if args.auto:
        stop = time.monotonic() + args.minuter * 60
        while time.monotonic() < stop:
            await asyncio.sleep(args.auto)
            await charm.talk(question)
        charm.provider.stop_advertising()
        return
    while True:
        try:
            cmd = (await asyncio.to_thread(input, "\nEnter = skicka provfrågan, m = mikrofon, q = sluta: ")).strip().lower()
        except EOFError:
            break
        if cmd == "q":
            break
        samples = await asyncio.to_thread(record_mic) if cmd == "m" else question
        if samples:
            await charm.talk(samples)
            await asyncio.sleep(0.2)
    charm.provider.stop_advertising()


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", line_buffering=True)
    asyncio.run(main())
