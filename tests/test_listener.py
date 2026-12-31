"""Offline tests. No Android command, SMS, device, or AI provider is called."""
import importlib.machinery
import importlib.util
import json
import os
import pathlib
import socket
import tempfile
import threading
import unittest
from unittest.mock import patch

root = pathlib.Path(__file__).resolve().parents[1]
loader = importlib.machinery.SourceFileLoader("superphone_listener", str(root / "wtp-listen"))
spec = importlib.util.spec_from_loader(loader.name, loader)
mod = importlib.util.module_from_spec(spec)
loader.exec_module(mod)

class ListenerTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        mod.STATE = self.tmp.name
        mod.LOG = os.path.join(self.tmp.name, "log.txt")
        mod.IPFILE = os.path.join(self.tmp.name, "tailscale_ip")
        mod.PEERFILE = os.path.join(self.tmp.name, "allowed_peers")
        self.actions = []
        self.clients = []
        self.workers = []

    def tearDown(self):
        for client in self.clients:
            client.close()
        for worker in self.workers:
            worker.join(2)
        self.tmp.cleanup()

    def socket_client(self, peer="100.64.1.2", allowed={"100.64.1.2"}):
        # Real TCP on loopback, fake the assigned peer only to exercise policy.
        with socket.socket() as srv:
            srv.bind(("127.0.0.1", 0))
            srv.listen(1)
            client = socket.create_connection(srv.getsockname(), timeout=3)
            server, _ = srv.accept()
        self.clients.append(client)
        def execute(name, argv):
            self.actions.append((name, argv))
            return "OK: "+name
        worker = threading.Thread(target=mod.handle, args=(server,(peer,12345),allowed,execute))
        worker.start()
        self.workers.append(worker)
        return client, client.makefile("rb")

    def events(self):
        return [json.loads(line) for line in pathlib.Path(mod.LOG).read_text().splitlines()]

    def test_nc_open_maps_confirm(self):
        c,f = self.socket_client()
        self.assertIn(b"ready",f.readline())
        c.sendall(b"open maps\n")
        self.assertIn(b"Type y to fire",f.readline())
        self.assertEqual(self.actions,[])
        c.sendall(b"y\n")
        self.assertEqual(f.readline(),b"OK: maps\n")
        self.assertIn("com.google.android.apps.maps",self.actions[0][1])
        c.sendall(b"quit\n"); f.close()
        self.assertEqual([e["event"] for e in self.events()],["request","approved","result"])

    def test_no_and_disconnect(self):
        c,f = self.socket_client(); f.readline()
        c.sendall(b"sendtext +15551234567 secret words\n"); f.readline()
        c.sendall(b"no\n"); self.assertEqual(f.readline(),b"Cancelled.\n")
        c.sendall(b"brightness 40%\n"); f.readline()
        c.shutdown(socket.SHUT_WR); self.assertEqual(f.readline(),b""); f.close()
        self.assertEqual(self.actions,[])
        self.assertEqual(sum(e["event"]=="cancelled" for e in self.events()),2)
        self.assertNotIn("secret words",pathlib.Path(mod.LOG).read_text())

    def test_timeout(self):
        with patch.object(mod,"APPROVAL_TIMEOUT",0.15):
            c,f = self.socket_client(); f.readline()
            c.sendall(b"open maps\n"); f.readline()
            self.assertEqual(f.readline(),b""); f.close()
        self.assertEqual(self.actions,[])
        self.assertTrue(any(e["event"]=="cancelled" for e in self.events()))

    def test_unauthorized_peer(self):
        c,f = self.socket_client(peer="100.64.1.99")
        self.assertEqual(f.readline(),b""); f.close()
        self.assertEqual(self.actions,[])
        self.assertEqual(self.events()[0]["event"],"connection_rejected")

    def test_invalid_action(self):
        c,f = self.socket_client(); f.readline()
        for raw in (b"rm -rf /\n",b"don't open maps\n",b"open maps; rm -rf /\n",b"brightness 256\n",b"url file:///etc/passwd\n",b"sendtext 911 hi\n"):
            c.sendall(raw); self.assertIn(b"invalid",f.readline())
        self.assertEqual(self.actions,[]); c.sendall(b"quit\n"); f.close()

    def test_bounded_lines(self):
        c,f = self.socket_client(); f.readline()
        c.sendall(b"x" * (mod.LIMIT+1)+b"\n")
        try:
            self.assertEqual(f.readline(),b"")
        except ConnectionResetError:
            pass
        f.close()
        self.assertEqual(self.actions,[])

    def test_brightness_and_sms(self):
        name,_,cmd = mod.parse("brightness 40%")
        self.assertEqual(cmd,["termux-brightness","102"])
        name,_,cmd = mod.parse("text +15551234567 hello")
        self.assertIn("android.intent.action.SENDTO",cmd)
        name,_,cmd = mod.parse("sendtext +15551234567 -n")
        self.assertEqual(name,"sendtext")
        with patch.object(mod.subprocess,"run") as proc:
            proc.return_value.returncode=0
            proc.return_value.stdout=proc.return_value.stderr=""
            self.assertTrue(mod.run(name,cmd).startswith("OK:"))
            self.assertEqual(proc.call_args.args[0],["termux-sms-send","-n","+15551234567"])
            self.assertEqual(proc.call_args.kwargs["input"],"-n")

    def test_config_fail_closed(self):
        pathlib.Path(mod.IPFILE).write_text("100.64.1.1")
        pathlib.Path(mod.PEERFILE).write_text("100.64.1.2\n100.64.1.3")
        self.assertEqual(mod.network_config(),("100.64.1.1",frozenset({"100.64.1.1","100.64.1.2","100.64.1.3"})))  # phone itself always allowed
        pathlib.Path(mod.PEERFILE).write_text("0.0.0.0")
        with self.assertRaises(ValueError): mod.network_config()
        pathlib.Path(mod.PEERFILE).write_text("100.64.1.2")
        pathlib.Path(mod.IPFILE).write_text("0.0.0.0")
        with self.assertRaises(ValueError): mod.network_config()

    def test_installer_embeds_exact_listener(self):
        install=(root/"install.sh").read_text()
        embedded=install.split("<<'SUPER_PHONE_LISTENER'\n",1)[1].split("\nSUPER_PHONE_LISTENER\n",1)[0]+"\n"
        self.assertEqual(embedded,(root/"wtp-listen").read_text())

if __name__=="__main__": unittest.main()
