# Host installation

Everything that is installed on the virtual machine itself, outside Docker.

Everything runs in one Linux VM. That isolates the lab from your PC and lets you take snapshots.

1. Download the Ubuntu Server ISO (the lab ran on **26.04.1 LTS**; 24.04 LTS is also supported by Docker) from [ubuntu.com](https://ubuntu.com/download/server).
2. In VMware Workstation, create a VM: **10240 MB RAM, 6 CPUs, 80 GB disk**.
3. Network: Network Adapter = **NAT** (VMnet8). Network Adapter 2 = **Host-only** (VMnet1, network `192.168.175.0/24`).
4. Install Ubuntu and tick **Install OpenSSH server**. This guide uses the username `soar`.
5. Log in on the VM console and run `ip -br a` to find the second adapter's name (usually `ens34`). Give it a fixed address:

```bash
sudo tee /etc/netplan/60-hostonly.yaml >/dev/null <<'EOF'
network:
  version: 2
  ethernets:
    ens34:
      dhcp4: false
      addresses: [192.168.175.10/24]
EOF
sudo chmod 600 /etc/netplan/60-hostonly.yaml
sudo netplan apply
```

6. From Windows, connect. Every `bash` block from here on runs inside this session.

```powershell
ssh soar@192.168.175.10
```

7. Install Docker, add swap, and raise the memory-map limit that the Wazuh indexer needs:

```bash
curl -fsSL https://get.docker.com -o get-docker.sh
sudo sh get-docker.sh
sudo usermod -aG docker "$USER"
sudo apt-get install -y git jq
echo 'vm.max_map_count=262144' | sudo tee /etc/sysctl.d/99-soar.conf
sudo sysctl --system >/dev/null
# Ubuntu may already have /swap.img; this adds 8 GB more
sudo fallocate -l 8G /swap2
sudo chmod 600 /swap2
sudo mkswap /swap2
sudo swapon /swap2
echo '/swap2 none swap sw 0 0' | sudo tee -a /etc/fstab
```

8. Log out and back in so the `docker` group applies.

**Check:**

```bash
docker run --rm hello-world && docker compose version && free -h && nproc
```
