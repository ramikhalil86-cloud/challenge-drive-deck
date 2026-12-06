import json
import socket
import time
from pynput.keyboard import Controller

keyboard = Controller()

# خريطة الأزرار الافتراضية (عدّلها حسب إعدادات لعبتك)
KEY_MAP = {
    "steer_left": "a",
    "steer_right": "d",
    "gas": "w",
    "brake": "s",
    "turn_left": "[",
    "turn_right": "]",
    "hazard": "f",
    "headlights": "l",
    "wipers": "p",
    "camera_view": "c",
    "horn": "h",
    "gear_r": "r",
    "gear_d": "e",
    "gear_p": "q",
}

active_keys = set()


def set_key_state(key_char, pressed: bool):
    if not key_char:
        return
    if pressed and key_char not in active_keys:
        keyboard.press(key_char)
        active_keys.add(key_char)
    elif not pressed and key_char in active_keys:
        keyboard.release(key_char)
        active_keys.discard(key_char)


def tap_key(key_char):
    if not key_char:
        return
    keyboard.press(key_char)
    time.sleep(0.05)
    keyboard.release(key_char)


def handle_packet(data: dict):
    msg_type = data.get("type")

    if msg_type == "analog":
        steer = float(data.get("steer", 0.0))
        gas = float(data.get("gas", 0.0))
        brake = float(data.get("brake", 0.0))

        set_key_state(KEY_MAP["steer_left"], steer < -0.15)
        set_key_state(KEY_MAP["steer_right"], steer > 0.15)
        set_key_state(KEY_MAP["gas"], gas > 0.10)
        set_key_state(KEY_MAP["brake"], brake > 0.10)

    elif msg_type == "action":
        action = data.get("action")
        val = data.get("value")

        if action == "horn_down":
            set_key_state(KEY_MAP["horn"], True)
        elif action == "horn_up":
            set_key_state(KEY_MAP["horn"], False)
        elif action == "gear":
            if val == "R":
                tap_key(KEY_MAP["gear_r"])
            elif val == "D":
                tap_key(KEY_MAP["gear_d"])
            elif val == "P":
                tap_key(KEY_MAP["gear_p"])
        elif action in KEY_MAP:
            tap_key(KEY_MAP[action])


def start_server():
    server_sock = socket.socket(
        socket.AF_BLUETOOTH, socket.SOCK_STREAM, socket.BTPROTO_RFCOMM
    )
    server_sock.bind((socket.BDADDR_ANY, 4))
    server_sock.listen(1)
    print("بانتظار اتصال الموبايل عبر Bluetooth RFCOMM على القناة 4...")

    while True:
        client_sock, addr = server_sock.accept()
        print("تم الاتصال من:", addr)
        buffer = ""
        try:
            while True:
                chunk = client_sock.recv(1024)
                if not chunk:
                    break
                buffer += chunk.decode("utf-8", errors="ignore")
                while "\n" in buffer:
                    line, buffer = buffer.split("\n", 1)
                    if line.strip():
                        handle_packet(json.loads(line))
        except Exception as err:
            print("تنبيه الاتصال:", err)
        finally:
            for k in list(active_keys):
                set_key_state(k, False)
            client_sock.close()
            print("تم فصل الموبايل، بانتظار اتصال جديد...")


if __name__ == "__main__":
    start_server()
