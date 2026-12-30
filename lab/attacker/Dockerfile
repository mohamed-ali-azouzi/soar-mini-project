FROM debian:13-slim
RUN apt-get update && apt-get install -y hydra openssh-client sshpass
COPY wrong-passwords.txt /wrong-passwords.txt
CMD ["sleep", "infinity"]
