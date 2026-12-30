FROM ubuntu:24.04
RUN apt-get update && apt-get install -y openssh-server rsyslog iptables sudo jq curl gpg lsb-release procps
RUN curl -fsSL https://packages.wazuh.com/key/GPG-KEY-WAZUH | gpg --dearmor -o /usr/share/keyrings/wazuh.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/wazuh.gpg] https://packages.wazuh.com/4.x/apt/ stable main" > /etc/apt/sources.list.d/wazuh.list \
 && apt-get update \
 && WAZUH_MANAGER=wazuh.manager WAZUH_AGENT_NAME=victim apt-get install -y wazuh-agent=4.14.12-1
# Containers have no kernel log, and Wazuh reads the classic timestamp format reliably
RUN sed -i '/imklog/d' /etc/rsyslog.conf \
 && printf '$ActionFileDefaultTemplate RSYSLOG_TraditionalFileFormat\n$RepeatedMsgReduction off\n' > /etc/rsyslog.d/00-lab.conf \
 && touch /var/log/auth.log && chown syslog:adm /var/log/auth.log \
 && sed -i 's/^session.*required.*pam_loginuid.so/session optional pam_loginuid.so/' /etc/pam.d/sshd
# Deliberate weakness for scenario 3: this user can create accounts
RUN useradd -m -s /bin/bash webadmin \
 && echo 'webadmin ALL=(root) NOPASSWD: /usr/sbin/useradd' > /etc/sudoers.d/webadmin \
 && chmod 440 /etc/sudoers.d/webadmin \
 && mkdir -p /run/sshd /srv/uploads && chown webadmin: /srv/uploads
COPY agent-extra.conf /tmp/agent-extra.conf
RUN cat /tmp/agent-extra.conf >> /var/ossec/etc/ossec.conf
COPY quarantine-file /var/ossec/active-response/bin/quarantine-file
RUN chown root:wazuh /var/ossec/active-response/bin/quarantine-file && chmod 750 /var/ossec/active-response/bin/quarantine-file
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
CMD ["/entrypoint.sh"]
