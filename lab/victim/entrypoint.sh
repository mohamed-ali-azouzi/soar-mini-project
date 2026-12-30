#!/bin/bash
set -e
echo "webadmin:${LAB_PASSWORD:?LAB_PASSWORD is not set}" | chpasswd
rm -f /run/rsyslogd.pid
rsyslogd
/usr/sbin/sshd
/var/ossec/bin/wazuh-control start
exec tail -F /var/ossec/logs/ossec.log
