# ДЗ-4: облака, уровни 6 и 8 на Terraform

Обозначения: `<...>` — значения, которые нужно подставить самому. Всё остальное — команды как есть.

## 0. Подготовка (один раз, macOS)

```bash
# yc CLI
curl -sSL https://storage.yandexcloud.net/yandexcloud-yc/install.sh | bash
exec -l $SHELL
yc init                     # выбрать облако, каталог, зону ru-central1-a

# Terraform
brew install terraform      # если не получится: скачать с https://hashicorp-releases.yandexcloud.net/terraform/

# Зеркало провайдеров Яндекса (registry.terraform.io из РФ часто недоступен)
cat > ~/.terraformrc <<'EOF'
provider_installation {
  network_mirror {
    url     = "https://terraform-mirror.yandexcloud.net/"
    include = ["registry.terraform.io/*/*"]
  }
  direct {
    exclude = ["registry.terraform.io/*/*"]
  }
}
EOF

# SSH-ключ (если ещё нет)
ls ~/.ssh/id_ed25519.pub || ssh-keygen -t ed25519
```

## 1. Учётные данные

```bash
export YC_TOKEN=$(yc iam create-token)
export YC_CLOUD_ID=$(yc config get cloud-id)
export YC_FOLDER_ID=$(yc config get folder-id)
```

## 2. Развёртывание

```bash
cd <папка с этими файлами>
terraform init
terraform plan
terraform apply            # ввести yes; ~3–5 минут
terraform output
```

Что создаётся:

- `hw4-net` / `hw4-subnet` (10.10.0.0/24);
- `hw4-vm` — ВМ уровня 6, единственная с публичным IP. Через неё же заходим на остальные (бастион);
- `vm-1`, `vm-2` — веб-ВМ **без публичных IP**. Сервер `server.py` ставится через cloud-init как systemd-сервис `web`, порт 8080;
- `hw4-nlb` — сетевой балансировщик, порт 80 → 8080, health check `GET /health` раз в 2 с;
- группы безопасности:
  - `hw4-sg-bastion`: SSH снаружи;
  - `hw4-sg-web`: порт 8080 только из публичных адресов (весь IPv4 без 10.0.0.0/8) и от health checks балансировщика, SSH только с бастиона.

## 3. Уровень 6: проверка

```bash
ssh student@<vm_external_ip>
hostname
ip -brief address
exit
```

Скриншоты из консоли: VPC → `hw4-net` → подсеть `hw4-subnet`; Compute → `hw4-vm` (видна подсеть).
В отчёт: диапазон подсети, внутренний IP ВМ, внешний IP (`terraform output`).

## 4. Уровень 8: три проверки

Подожди 1–2 минуты после apply, пока ВМ загрузятся и health checks станут HEALTHY
(консоль: Network Load Balancer → `hw4-nlb` → целевая группа).

**Проверка 1. Ответы от обеих ВМ**

```bash
for i in $(seq 1 10); do curl -s http://<nlb_ip>/; echo; done
```

Должны быть и `Hello from vm-1`, и `Hello from vm-2`. Если всё время отвечает одна ВМ (NLB привязывает соединение к адресу клиента), запусти тот же цикл с бастиона: `ssh student@<vm_external_ip>`, затем повтори `curl`. Или сделай запросы с телефона по мобильной сети.

**Проверка 2. Отказ одной ВМ**

```bash
ssh -J student@<vm_external_ip> student@<IP vm-1 из web_internal_ips>
sudo systemctl stop web
exit
# подождать ~10 секунд, в консоли vm-1 станет UNHEALTHY
for i in $(seq 1 10); do curl -s http://<nlb_ip>/; echo; done   # отвечает только vm-2
```

Вернуть сервис: тот же ssh, затем `sudo systemctl start web`.

**Проверка 3. Прямой доступ закрыт**

- Скриншот списка ВМ: у `vm-1` и `vm-2` нет публичного IP.
- Скриншот правил `hw4-sg-web`.
- Попытка с другой ВМ сети (бастион) напрямую на порт приложения:

```bash
ssh student@<vm_external_ip>
curl -v --max-time 5 http://<IP vm-1>:8080/     # ожидаемо: timeout
```

Схема для отчёта:

```mermaid
flowchart LR
    C["Клиент (интернет)"] -->|":80"| NLB["hw4-nlb"]
    NLB -->|":8080 + health /health"| V1["vm-1 (без публ. IP)"]
    NLB -->|":8080 + health /health"| V2["vm-2 (без публ. IP)"]
    U["Ты"] -->|"SSH :22"| B["hw4-vm (публ. IP)"]
    B -->|"SSH :22"| V1
    B -->|"SSH :22"| V2
    B -. "x :8080 запрещено SG" .-> V1
    subgraph S["hw4-subnet 10.10.0.0/24"]
        B
        V1
        V2
    end
```

## 5. Удаление

```bash
terraform destroy          # ввести yes
```
