# Publicar o jogo numa VPS (M6) — copiar e colar

O que fica no ar: `https://SEU_DOMINIO` (login do site, porque os sprites da wiki são de uso pessoal) → o jogo no browser;
o servidor do jogo roda na mesma VPS e o browser fala com ele por `wss://SEU_DOMINIO/ws` (o menu já preenche esse endereço).
Arquivos: `deploy/3draria.service` (systemd), `deploy/Caddyfile` (HTTPS), `scripts/deploy.sh` (publica do seu PC).
Senhas só na VPS (`/etc/3draria.env` e `/etc/caddy/Caddyfile`), nunca no git.

## 1. O que você precisa
- VPS com **Ubuntu 24.04, x86_64 (Intel/AMD; ARM não serve: o Godot baixado é x86_64)**, 2 vCPU, 2–4 GB de RAM.
  Medido com 10 jogadores-robô por 5 min: servidor a 60 quadros/s, ~20% de um núcleo, ~180 MB de RAM, ~20 KB/s por jogador.
- Um domínio apontando para o IP da VPS. Grátis: crie um subdomínio em duckdns.org e ponha o IP da VPS nele.
- Entrar na VPS por SSH com chave, do seu PC (`ssh root@IP` ou o usuário que o provedor deu, com sudo).

## 2. Preparar a VPS (uma vez; na VPS)
```sh
sudo apt update && sudo apt install -y caddy unzip rsync ufw
sudo adduser --disabled-password --gecos "" draria
sudo mkdir -p /home/draria/.ssh && sudo cp ~/.ssh/authorized_keys /home/draria/.ssh/ && sudo chown -R draria: /home/draria/.ssh
sudo mkdir -p /var/www/3draria && sudo chown draria: /var/www/3draria
sudo usermod -aG systemd-journal draria
sudo ufw allow OpenSSH && sudo ufw allow 80,443/tcp && sudo ufw --force enable
```
(O firewall deixa só SSH e web: a porta 8070 do jogo fica fechada por fora; ele entra pelo Caddy, já com TLS.)

## 3. Primeira publicação (no seu PC, na pasta do jogo)
```sh
git pull && scripts/deploy.sh draria@SEU_DOMINIO
```
Exporta o jogo, manda o build e o projeto e baixa o Godot na VPS. Na primeira vez termina com "o serviço 3draria não está rodando": é o passo 4.

## 4. Ligar o servidor e o site (uma vez; na VPS)
Senha do servidor (a que você passa aos amigos) e o mundo:
```sh
printf 'DRARIA_PASSWORD=%s\nDRARIA_WORLD=user://worlds/servidor.wld\n' 'TROQUE-ESTA-SENHA' | sudo tee /etc/3draria.env >/dev/null && sudo chmod 600 /etc/3draria.env
sudo cp /home/draria/3draria/deploy/3draria.service /etc/systemd/system/ && sudo systemctl daemon-reload && sudo systemctl enable --now 3draria
sudo journalctl -u 3draria -f
```
Na primeira vez ele assa o mundo (2–4 min). Espere `servidor na porta 8070 (OK) ... com senha` e saia com Ctrl+C.

Site (troque `meujogo.duckdns.org` e `amigos`; o `caddy hash-password` pede a senha do site duas vezes: digite, Enter, de novo, Enter):
```sh
H=$(caddy hash-password) && sudo cp /home/draria/3draria/deploy/Caddyfile /etc/caddy/Caddyfile && sudo sed -i "s|SEU_DOMINIO|meujogo.duckdns.org|; s|USUARIO HASH|amigos $H|" /etc/caddy/Caddyfile
sudo caddy validate --config /etc/caddy/Caddyfile && sudo systemctl reload caddy
```

## 5. Jogar
Cada um abre `https://SEU_DOMINIO` no **Chrome ou Firefox** (Safari não foi testado), entra com o login do site, cria um personagem
(a aparência e a dificuldade vão para a conta nova), **Selecionar Mundo → Multijogador**: o endereço já vem preenchido; senha do servidor,
nome e uma senha do personagem (a primeira vez cria a conta) → Entrar. O personagem e o mapa ficam no servidor.

## 6. Atualizar o jogo (no seu PC)
```sh
git pull && scripts/deploy.sh draria@SEU_DOMINIO
```
O servidor salva o mundo, sai e volta com o código novo (~10 s); quem estava dentro cai e entra de novo. Quem ficou com a página velha
aberta recebe "atualize a página" (F5; se insistir, Ctrl+Shift+R). Mudou a geração do mundo? Nada muda no mundo que já existe (ver 8).

## 7. Ver como está (na VPS)
```sh
systemctl status 3draria
sudo journalctl -u 3draria -n 50
sudo journalctl -u 3draria | grep carga:
```
A linha `carga:` sai a cada minuto com alguém dentro: quadros/s (60 = folga), pior quadro, CPU (100% = um núcleo cheio), inimigos.
Mande essas linhas quando jogarem pela primeira vez.

## 8. Cópias, restaurar e mundo novo (na VPS)
Tudo fica em `~draria/.local/share/godot/app_userdata/3draria/`: `worlds/servidor.wld` (o mundo, salvo a cada 5 min e ao parar),
`server/players/*.plr` (as contas) e `server/backups/AAAA-MM-DD/` (uma cópia por dia dos dois, 7 dias).
- Trazer as cópias para o seu PC: `rsync -az draria@SEU_DOMINIO:.local/share/godot/app_userdata/3draria/server/backups/ ~/3draria-copias/`
- Restaurar um dia (troque a data):
  ```sh
  sudo systemctl stop 3draria
  sudo -u draria sh -c 'cd ~/.local/share/godot/app_userdata/3draria && D=server/backups/2026-12-01 && cp $D/servidor.wld worlds/ && cp $D/*.plr server/players/'
  sudo systemctl start 3draria
  ```
- Mundo novo, mesmos personagens: troque o nome do mundo e reinicie (o antigo fica no disco; voltar = o nome antigo):
  ```sh
  sudo sed -i 's|^DRARIA_WORLD=.*|DRARIA_WORLD=user://worlds/mundo2.wld|' /etc/3draria.env && sudo systemctl restart 3draria
  ```
- Esqueceram a senha do personagem: `sudo -u draria rm ~draria/.local/share/godot/app_userdata/3draria/server/players/NOME.plr`
  (perde o personagem; o próximo login com esse nome cria a conta de novo).

## 9. Teste de carga (no seu PC ou aqui na sessão; não na VPS ligada)
`scripts/load-test.sh 10 300`: servidor preso a 1 núcleo + 10 robôs (`tests/load.gd`) andando e cavando por 5 min, à noite.
Alvo: 60 quadros/s e < 50 KB/s por jogador. Os robôs pesam (~1 GB de RAM e 2 núcleos para 10).
