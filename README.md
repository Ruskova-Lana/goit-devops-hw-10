# Terraform: універсальний модуль RDS + CI/CD (Jenkins, Argo CD)

Terraform розгортає в AWS (`us-west-2`) базу даних (звичайну RDS або Aurora) і кластер EKS з Jenkins та Argo CD. Після коміту в репозиторій
Django-застосунку новий образ збирається, потрапляє в ECR і розгортається в кластері без ручних дій.

## Модуль `rds`

Одна змінна `use_aurora` визначає, що буде створено:

| | `use_aurora = false` | `use_aurora = true` |
|---|---|---|
| База даних | одна `aws_db_instance` | `aws_rds_cluster` + writer |
| Parameter group | `aws_db_parameter_group` | `aws_rds_cluster_parameter_group` |
| `multi_az = true` | standby в іншій AZ | щонайменше один reader |
| Типовий клас | `db.t4g.micro` | `db.t4g.medium` |

В обох режимах також створюються DB Subnet Group і Security Group.

### Приклад використання

Мінімальний виклик створює PostgreSQL 16 на RDS:

```hcl
module "rds" {
  source = "./modules/rds"

  name                = "my-db"
  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.private_subnet_ids
  allowed_cidr_blocks = [module.vpc.vpc_cidr_block]
}
```

Aurora MySQL з реплікою і власними параметрами:

```hcl
module "orders_db" {
  source = "./modules/rds"

  name           = "orders-db"
  use_aurora     = true
  engine         = "mysql"
  engine_version = "8.0"
  instance_class = "db.r6g.large"
  multi_az       = true

  vpc_id                     = module.vpc.vpc_id
  subnet_ids                 = module.vpc.private_subnet_ids
  allowed_security_group_ids = [module.eks.cluster_security_group_id]

  parameters = {
    max_connections = { value = "200" }
  }
}
```

Модуль можна підключати кілька разів з різними `name`.

### Як змінити тип БД, рушій або клас інстансу

Після кожної зміни перегляньте `terraform plan`, а потім виконайте `terraform apply`.

**Тип БД (RDS ↔ Aurora).** У `terraform.tfvars`:

```hcl
use_aurora = true # false — звичайна RDS instance
```

**Клас інстансу.** Також у `terraform.tfvars`. Якщо не вказувати, модуль обере клас під режим. Aurora не підтримує `micro`.

```hcl
db_instance_class = "db.r6g.large"
```

**Рушій і версія.** У блоці `module "rds"` файлу `main.tf`. Змінюйте їх разом:

```hcl
engine         = "mysql" # postgres або mysql
engine_version = "8.4"   # для Aurora MySQL — "8.0"
```

Назву рушія для Aurora і family для parameter group модуль визначає сам. Для PostgreSQL вказуйте `"16"` або `"16.6"`.

**Висока доступність.** У тому самому блоці:

```hcl
multi_az             = true
aurora_replica_count = 2 # лише для Aurora
```

**Параметри БД.** У тому самому блоці. Базові значення, яких тут немає, зберігаються:

```hcl
parameters = {
  work_mem        = { value = "16384" }
  max_connections = { value = "200", apply_method = "pending-reboot" }
}
```

> Зміна `use_aurora` або `engine` **видаляє стару БД разом з даними** і створює нову. Перенесення даних модуль не виконує.

### Змінні модуля

| Змінна | Тип | За замовчуванням | Опис |
|---|---|---|---|
| `name` | string | обов'язкова | Ідентифікатор instance або кластера і префікс імен інших ресурсів. Малі латинські літери, цифри, дефіси |
| `vpc_id` | string | обов'язкова | ID VPC, у якій створюється security group |
| `subnet_ids` | list(string) | обов'язкова | Підмережі для DB Subnet Group: щонайменше дві, у різних AZ |
| `use_aurora` | bool | `false` | `true`: Aurora Cluster з writer, `false`: одна звичайна RDS instance |
| `engine` | string | `"postgres"` | Рушій БД: `postgres` або `mysql`. Для Aurora перетворюється на `aurora-postgresql` / `aurora-mysql` |
| `engine_version` | string | `null` | Версія рушія. `null`: PostgreSQL 16, MySQL 8.4, Aurora MySQL 8.0 |
| `instance_class` | string | `null` | Клас інстансу (CPU і пам'ять). `null`: `db.t4g.micro` для RDS, `db.t4g.medium` для Aurora |
| `multi_az` | bool | `false` | Висока доступність: standby в іншій AZ для RDS, щонайменше один reader для Aurora |
| `aurora_replica_count` | number | `0` | Кількість reader-реплік Aurora, 0–15 (для RDS ігнорується) |
| `parameters` | map(object) | `{}` | Параметри БД, що доповнюють або перевизначають базові: `{ value, apply_method }`. Для статичних потрібен `apply_method = "pending-reboot"` |
| `db_name` | string | `"app_db"` | Назва бази, що створюється разом з БД |
| `master_username` | string | `"dbadmin"` | Логін адміністратора. `admin` зарезервований у PostgreSQL |
| `master_password` | string | `null` | Пароль адміністратора. `null` (рекомендовано): пароль генерує і зберігає Secrets Manager |
| `port` | number | `null` | Порт БД. `null`: 5432 для PostgreSQL, 3306 для MySQL |
| `allowed_security_group_ids` | list(string) | `[]` | Security groups, з яких дозволено підключення. Якщо цей список і `allowed_cidr_blocks` порожні, доступу немає |
| `allowed_cidr_blocks` | list(string) | `[]` | CIDR-блоки, з яких дозволено підключення |
| `publicly_accessible` | bool | `false` | Чи отримує БД публічну IP-адресу (потрібні публічні підмережі) |
| `allocated_storage` | number | `20` | Початковий розмір диска, GiB (лише RDS) |
| `max_allocated_storage` | number | `100` | Межа автоматичного збільшення диска, GiB; `0` вимикає його (лише RDS) |
| `backup_retention_period` | number | `7` | Скільки днів зберігати автоматичні резервні копії (для Aurora щонайменше 1) |
| `deletion_protection` | bool | `false` | Забороняє видалити БД, доки ввімкнено |
| `skip_final_snapshot` | bool | `false` | `true`: не робити фінальний знімок під час видалення БД |
| `apply_immediately` | bool | `false` | `true`: застосовувати зміни одразу, `false`: у вікно обслуговування |
| `tags` | map(string) | `{}` | Додаткові теги для ресурсів модуля |

Базові параметри: `max_connections`, `log_statement`, `work_mem` для PostgreSQL. У MySQL двох останніх немає, тому
там використовуються `max_connections`, `slow_query_log`, `sort_buffer_size`.

### Змінні кореневого проєкту

Задаються у `terraform.tfvars`:

| Змінна | Тип | За замовчуванням | Опис |
|---|---|---|---|
| `use_aurora` | bool | `false` | Передається в модуль `rds`: Aurora або звичайна RDS |
| `db_instance_class` | string | `null` | Передається в `instance_class` модуля `rds` |
| `github_token` | string | обов'язкова | GitHub-токен з правом запису в GitOps-репозиторій |
| `github_username` | string | `"Ruskova-Lana"` | Користувач GitHub, від імені якого Jenkins пушить зміни |
| `aws_region` | string | `"us-west-2"` | Регіон AWS. У блоці `backend "s3"` його треба змінити окремо |
| `app_repo_url` | string | репозиторій `goit-devops-hw-04` | Репозиторій з кодом Django |
| `app_repo_branch` | string | `"lesson-4"` | Гілка, яку збирає Jenkins |
| `gitops_repo_url` | string | репозиторій `goit-devops-hw-10` | Репозиторій з `Jenkinsfile` і Helm-чартом |
| `gitops_repo_branch` | string | `"lesson-db-module"` | Гілка GitOps-репозиторію |
| `gitops_repo_private` | bool | `false` | `true`, якщо GitOps-репозиторій приватний |
| `admin_allowed_cidrs` | list(string) | `["0.0.0.0/0"]` | CIDR-блоки з доступом до Jenkins і Argo CD |

### Виводи

`endpoint`, `reader_endpoint`, `port`, `db_name`, `master_username`, `master_user_secret_arn`, `engine`,
`engine_version`, `security_group_id`, `subnet_group_name`, `parameter_group_name`. Вони однакові в обох режимах.

### Перевірка підключення

БД доступна лише з кластера EKS. Логін і пароль:

```bash
aws secretsmanager get-secret-value --region us-west-2 \
  --secret-id "$(terraform output -raw rds_master_user_secret_arn)" --query SecretString --output text
```

Підключення з тимчасового пода (запитає пароль):

```bash
kubectl run psql --rm -it --image=postgres:16-alpine --restart=Never -- \
  psql "host=$(terraform output -raw rds_endpoint) user=django_user dbname=django_db sslmode=require"
```

У psql `SHOW work_mem;` має повернути `8MB`, а `SHOW log_statement;` має повернути `ddl`.

> Django-застосунок з Helm-чарта поки працює з власним PostgreSQL у кластері, а не з цією БД.

## Схема CI/CD

```
 goit-devops-hw-04 (код Django + Dockerfile, гілка lesson-4)
        │  Jenkins перевіряє зміни кожні 5 хв
        ▼
 Jenkins → тимчасовий под-агент у Kubernetes (jnlp + kaniko + git)
        │
        ├─ 1. Checkout              клонує код застосунку
        ├─ 2. Build & push to ECR   Kaniko збирає образ  ──►  Amazon ECR  (тег <№ збірки>-<коміт>)
        └─ 3. Update Helm chart     комітить новий тег   ──►  goit-devops-hw-10, lesson-db-module
                                                              charts/django-app/values.yaml
                                                                     │  Argo CD перевіряє Git щохвилини
                                                                     ▼
                                              Argo CD Application → автосинхронізація → EKS
```

Використовуються два репозиторії:

| Репозиторій | Що в ньому | Хто змінює |
|---|---|---|
| `goit-devops-hw-04`, гілка `lesson-4` | Код Django, `Dockerfile` | Розробник |
| `goit-devops-hw-10`, гілка `lesson-db-module` (цей) | Terraform, `Jenkinsfile`, Helm-чарт | Розробник і Jenkins (лише тег образу) |

Jenkins стежить тільки за репозиторієм застосунку, тому його власний коміт з тегом не запускає нову збірку.

## Структура проєкту

```
├── main.tf                  # Провайдери і підключення модулів
├── backend.tf               # Бекенд для стейтів (S3 + DynamoDB), версії провайдерів
├── variables.tf             # Регіон, репозиторії, GitHub-токен, дозволені CIDR, тип БД
├── outputs.tf               # Адреси та паролі Jenkins і Argo CD, ECR, EKS, RDS
├── terraform.tfvars.example # Приклад значень
├── Jenkinsfile              # Pipeline: Kaniko → ECR → оновлення тегу в Git
│
├── modules/
│   ├── s3-backend/          # S3-бакет і DynamoDB-таблиця
│   ├── vpc/                 # VPC, підмережі, IGW, NAT, маршрути
│   ├── ecr/                 # ECR-репозиторій
│   ├── eks/                 # Кластер, вузли, OIDC-провайдер, metrics-server
│   │   └── aws_ebs_csi_driver.tf  # EBS CSI driver (диск для Jenkins)
│   ├── rds/                 # База даних
│   │   ├── rds.tf           # Звичайна RDS instance
│   │   ├── aurora.tf        # Aurora Cluster, writer і readers
│   │   └── shared.tf        # Subnet group, security group, спільна логіка
│   ├── jenkins/             # Helm release Jenkins, IAM-роль агентів, StorageClass
│   │   └── values.yaml      # Плагіни, credentials і pipeline job (JCasC)
│   └── argo_cd/
│       ├── argo_cd.tf       # Helm release Argo CD і release з applications
│       ├── values.yaml      # Конфігурація Argo CD
│       └── charts/          # Чарт, що створює Application і repository
│
└── charts/django-app/       # Helm-чарт застосунку, за ним стежить Argo CD
```

## Передумови

- Terraform `>= 1.5`, AWS CLI v2, kubectl;
- `aws configure` з правами на S3, DynamoDB, EC2/VPC, ECR, EKS, RDS, Secrets Manager, IAM;
- цей проєкт запушений у гілку `lesson-db-module` репозиторію `goit-devops-hw-10`. Jenkins бере звідти `Jenkinsfile`,
  а Argo CD бере чарт;
- GitHub-токен: **Settings → Developer settings → Fine-grained tokens**, доступ до репозиторію
  `goit-devops-hw-10`, дозвіл **Contents: Read and write**. Гілка `lesson-db-module` не повинна бути захищена від прямого push.

Для інших репозиторіїв змініть `app_repo_url`, `app_repo_branch` і `gitops_repo_url` у `terraform.tfvars`.

## 1. Застосування Terraform

```bash
cp terraform.tfvars.example terraform.tfvars   # впишіть github_token
```

Файл `terraform.tfvars` є в `.gitignore`. Токен також можна передати через змінну середовища `TF_VAR_github_token`.

Бекенд посилається на бакет, який створює цей же проєкт, тому перший запуск складається з кількох кроків:

1. Закоментуйте блок `backend "s3" { ... }` у `backend.tf`.
2. Створіть інфраструктуру:

   ```bash
   terraform init
   terraform plan
   terraform apply
   ```

3. Розкоментуйте блок `backend "s3"` і перенесіть стейт у S3:

   ```bash
   terraform init -migrate-state
   ```

> Назва S3-бакета глобально унікальна. Якщо `goit-devops-lesson-10-tfstate` зайнята, замініть її в `main.tf` і `backend.tf`.

Доступ до кластера:

```bash
aws eks update-kubeconfig --region us-west-2 --name lesson-10-eks
kubectl get nodes
kubectl get pods -A
```

## 2. Перевірка Jenkins job

```bash
terraform output -raw jenkins_url
terraform output -raw jenkins_admin_password   # логін: admin
```

1. Відкрийте Jenkins і увійдіть. DNS-ім'я LoadBalancer починає працювати через кілька хвилин після створення.
2. Job **django-app-ci** уже створений через Configuration as Code. Перша збірка стартує сама протягом 5 хвилин
   або одразу після **Build Now**.
3. Дочекайтеся успішного завершення трьох етапів: `Checkout`, `Build & push to ECR`, `Update Helm chart`.

Перевірка результату:

```bash
# под-агент під час збірки
kubectl get pods -n jenkins -w

# новий образ в ECR
aws ecr describe-images --region us-west-2 --repository-name lesson-10-django-app \
  --query 'imageDetails[].imageTags' --output text
```

У гілці `lesson-db-module` цього репозиторію з'явиться коміт `ci: update django-app image tag to ...`.

## 3. Перевірка результату в Argo CD

```bash
terraform output -raw argocd_url
terraform output -raw argocd_admin_password    # логін: admin
```

Сертифікат самопідписаний, тому браузер покаже попередження.

1. Відкрийте застосунок **django-app**. Після першої збірки він має статуси `Synced` і `Healthy`.
2. У **History and rollback** видно синхронізацію з комітом від Jenkins.

Те саме через kubectl:

```bash
kubectl get application django-app -n argocd
kubectl get pods,svc,hpa -n django-app
kubectl get deployment django-app -n django-app -o jsonpath='{.spec.template.spec.containers[0].image}'
kubectl get svc django-app -n django-app -o jsonpath='{.status.loadBalancer.ingress[0].hostname}'
```

За останньою адресою (`http://<hostname>`) відкриється сторінка Django з написом `Connected to PostgreSQL: ...`.

> До першої збірки поди застосунку мають статус `ImagePullBackOff`. Це очікувано: образу в ECR ще немає.

### Перевірка всього ланцюжка

Змініть, наприклад, текст у `core/views.py` репозиторію `goit-devops-hw-04` і запуште в `lesson-4`.
Jenkins запустить збірку, оновить тег, а Argo CD розгорне нову версію.

## Як це влаштовано

- **Образ збирає Kaniko**, тому Docker daemon і привілейовані контейнери в кластері не потрібні.
- **Доступ до ECR дає IAM-роль** (IRSA), прив'язана до ServiceAccount `jenkins-agent`. Вона дозволяє push лише
  в один репозиторій. Статичних ключів AWS у Jenkins немає.
- **Jenkins налаштований кодом** (JCasC): credentials, змінні середовища і job описані в `modules/jenkins/values.yaml`.
- **Адресу ECR-репозиторію** Terraform передає в Application як параметр `image.repository`, тому ID акаунта AWS
  не зберігається в Git. Jenkins змінює лише `image.tag`.
- **Argo CD синхронізує автоматично**: `prune` видаляє з кластера те, що зникло з Git, а `selfHeal` скасовує ручні зміни.
- **Applications встановлюються окремим Helm-релізом**, бо CRD `Application` з'являється лише після встановлення Argo CD.

## Безпека

- Jenkins доступний через HTTP, а за замовчуванням Jenkins і Argo CD відкриті для всіх адрес. Обмежте доступ своєю IP-адресою:
  `admin_allowed_cidrs = ["<ваша IP>/32"]` у `terraform.tfvars`.
- GitHub-токен і паролі зберігаються у стейті Terraform. Бакет зі стейтом зашифрований і закритий для публічного доступу.
- Пароль БД і `DJANGO_SECRET_KEY` лежать у ConfigMap чарта, а дані PostgreSQL в `emptyDir`. Це підходить лише
  для навчального стенду.

## Можливі проблеми

| Симптом | Що перевірити |
|---|---|
| Job не знаходить `Jenkinsfile` | Проєкт запушений у `lesson-db-module`, токен має доступ до репозиторію |
| `403` на етапі `Update Helm chart` | Дозвіл токена **Contents: Read and write**, захист гілки `lesson-db-module` |
| Application у статусі `Unknown` | Для приватного репозиторію потрібно `gitops_repo_private = true` |
| `ImagePullBackOff` після збірки | Чи є в ECR тег, вказаний у `charts/django-app/values.yaml` |

## Видалення

1. Закоментуйте блок `backend "s3"` у `backend.tf`.
2. Поверніть стейт локально і видаліть ресурси:

   ```bash
   terraform init -migrate-state
   terraform destroy
   ```

Terraform спершу видаляє застосунок, Argo CD і Jenkins разом з їхніми LoadBalancer, а потім кластер і VPC.

> EKS, три вузли EC2, NAT Gateway, база даних і три LoadBalancer тарифікуються погодинно. Не залишайте інфраструктуру
> запущеною без потреби.
