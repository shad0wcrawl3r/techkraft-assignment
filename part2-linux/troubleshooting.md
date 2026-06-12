
#### 1. How would you verify network connectivity from your jump host?

From the jump host:

```bash
ping 10.0.1.50
traceroute 10.0.1.50
nc -zv 10.0.1.50 22
```

If connectivity fails, check Security Groups, NACLs, routing, and confirm SSH is listening on the expected port.

#### 2. Once you confirm network is working, how would you check if SSH service is running?

Connect via SSM or Serial Console and check:

```bash
systemctl status sshd
journalctl -xefu sshd
ss -tulpn | grep :22
```

Also verify the configured SSH port in `/etc/ssh/sshd_config`.

#### 3. If SSH is running but you still can't connect, what could be the issue?

* SSH listening only on localhost
* Host firewall (iptables/ufw) blocking access
* Wrong SSH port
* Disk full
* Too many connections / conntrack table full

#### 4. How would you check CPU, memory, and disk usage?

```bash
top        # CPU
free -h    # Memory
df -h      # Disk usage
du -hs /*  # Large directories
```

#### 5. How would you check recent system logs for errors?

```bash
dmesg
journalctl -xe
tail -f /var/log/syslog
```
