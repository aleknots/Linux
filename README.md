# Linux

![Bash](https://img.shields.io/badge/Bash-5-4EAA25?logo=gnubash&logoColor=white)
![Ubuntu](https://img.shields.io/badge/Ubuntu-22.04%20%7C%2024.04%20%7C%2026.04-E95420?logo=ubuntu&logoColor=white)
![Debian](https://img.shields.io/badge/Debian-12-A80030?logo=debian&logoColor=white)
![Licença](https://img.shields.io/badge/License-MIT-green.svg)

Scripts Bash para tarefas comuns de administração de servidores Linux: Docker, MongoDB, disco com LVM e swap.

## Scripts

| Script | O que faz | Sistemas |
| --- | --- | --- |
| `install-docker.sh` | Docker Engine, Buildx e Compose do repositório oficial; coloca o seu usuário no grupo `docker` | Ubuntu 22.04/24.04/26.04, Debian 12 |
| `install-mongodb8.sh` | MongoDB 8.0 com autenticação: cria o admin e o usuário da aplicação e depois liga o `authorization` | Ubuntu 22.04 e 24.04 |
| `uninstall-mongo.sh` | Remove o MongoDB por completo: pacotes, repositório, chave, config, **dados** e logs | Ubuntu/Debian |
| `create-lvm-xfs.sh` | Assistente: disco novo → partição GPT → PV/VG/LV → XFS → montagem e `/etc/fstab` | Qualquer Linux com LVM |
| `create-swap.sh` | Swap do tamanho escolhido: no disco temporário da VM Azure (waagent) ou num arquivo `/swapfile` | Qualquer Linux |

## Uso

```bash
./install-docker.sh                       # rode como seu usuário (usa sudo); depois: newgrp docker
sudo ./install-mongodb8.sh                # pede as senhas sem mostrar na tela
sudo ADMIN_PWD='...' APP_DB=live APP_USER=live APP_PWD='...' ./install-mongodb8.sh   # sem perguntas
sudo ./uninstall-mongo.sh                 # pede para digitar "yes"; --yes pula a pergunta
sudo ./create-lvm-xfs.sh                  # pergunta o disco (ex.: sdc ou nvme1n1) e o ponto de montagem
sudo ./create-swap.sh                     # pergunta o tamanho em MB
sudo SWAP_SIZE=4096 ./create-swap.sh      # sem perguntas
```

### Detalhes

- **MongoDB:** os dados ficam em `/data` e o serviço passa a escutar em `0.0.0.0:27017` com autenticação. Libere a porta só para quem precisa (firewall, NSG ou security group).
- **LVM:** o script recusa um disco que já tenha partições, para não apagar dados por engano. Discos NVMe funcionam (`nvme1n1` → `nvme1n1p1`). A linha do `/etc/fstab` usa `nofail`: se o disco sumir, a VM ainda sobe.
- **Swap:** numa VM Azure (com `/etc/waagent.conf`), o script configura o agente para criar a swap no disco temporário, que é o recomendado lá; em qualquer outro Linux, cria o arquivo e registra no `/etc/fstab`. Pode rodar de novo para mudar o tamanho.

## Correções desta revisão (01/12/2026)

- `uninstall-mongo.sh` **instalava** o MongoDB em vez de remover (o conteúdo era uma cópia de um script de instalação).
- `create-swap.sh` só funcionava em VM Azure; agora cria arquivo de swap nos outros casos, valida o tamanho e não duplica a linha no `/etc/fstab`.
- `install-docker.sh` usava o repositório do Ubuntu também no Debian e o formato antigo de chave; agora detecta a distro, usa `/etc/apt/keyrings/docker.asc` e o formato deb822.
- `create-lvm-xfs.sh` errava o nome da partição em discos NVMe e podia apagar um disco já em uso.
- `install-mongodb8.sh` passou a aceitar o Ubuntu 22.04 além do 24.04.

## Validação

- `shellcheck` sem avisos em todos os scripts.
- `install-docker.sh` executado em containers **Debian 12, Ubuntu 24.04 e Ubuntu 26.04**: Docker 29.10 instalado e usuário no grupo `docker`.
- `create-swap.sh` (128 MB e depois 64 MB, sem duplicar o fstab) e `create-lvm-xfs.sh` (LV XFS montado, recusa de disco já particionado) executados num container privilegiado com disco de loop.
- `uninstall-mongo.sh` removeu os 9 pacotes do MongoDB 8 instalados num Ubuntu 24.04.
- `install-mongodb8.sh` testado até a etapa do `systemctl` (o container não tem systemd); as etapas com o serviço rodando precisam de uma VM.

## Licença

Distribuído sob a [Licença MIT](LICENSE).
