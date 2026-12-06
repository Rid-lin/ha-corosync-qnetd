# Corosync QNetD (QNet-демон corosync)

![Supports amd64 architecture][amd64-shield]
![Supports aarch64 architecture][aarch64-shield]
![Supports armv7 architecture][armv7-shield]
![Supports armhf architecture][armhf-shield]
![Supports i386 architecture][i386-shield]

Запускает [демон corosync-qnetd](https://github.com/corosync/corosync-qdevice)
внутри Home Assistant, чтобы он работал как **внешний арбитр кворума
(QDevice)** для двухнодового кластера **Proxmox VE**.

## Почему

Двухнодовый кластер PVE из двух нод имеет кворум = 2 голоса из 2. При
отказе одной ноды выжившая теряет кворум: corosync переходит в режим
read-only, и `pve-ha-manager` перестаёт управлять HA-ресурсами (VM/контейнеры
замирают). QDevice добавляет третий, «перетягивающий» голос, который живёт
вне обеих нод.

## Важные требования

- Home Assistant должен работать на оборудовании, которое **не** является
  одной из двух нод PVE и не является VM на них. Иначе арбитр умрёт вместе с
  нодой, на которой он крутится.
- обе ноды PVE должны иметь доступ к хосту Home Assistant по TCP **5403**
  (порт по умолчанию, можно изменить).
- Работающий двухнодовый кластер PVE (`pvecm status` работает).

## Установка

1. В Home Assistant: **Настройки → Дополнения → Магазин дополнений → ⋮ → Репозитории**.
2. Добавьте URL этого репозитория: `https://github.com/Rid-lin/ha-corosync-qnetd`.
3. Найдите **Corosync QNetD** в магазине и нажмите **Установить**.
4. Запустите дополнение. При первом старте генерируется CA qnetd, а его
   отпечаток SHA-256 выводится в лог дополнения.
5. **Ручное TLS-настройка без SSH** (обязательно, чтобы подключить QDevice к qnetd без SSH):
   См. раздел **Подключение кластера PVE** ниже.

## Документация

Полная документация (English): [corosync-qnetd/DOCS.md](DOCS.md)
Полная документация (русский): [corosync-qnetd/DOCS.ru.md](DOCS.ru.md)

## Опции

| Опция           | По умолчанию | Описание                                                                 |
|-----------------|--------------|--------------------------------------------------------------------------|
| `port`          | `5403`       | TCP-порт qnetd.                                                          |
| `verbose_debug` | `false`      | Максимально подробный лог (`-d -d`); полезно при отладке TLS-подключений. |
| `cluster_name`  | `pve`        | Имя кластера PVE; должно совпадать с `pvecm status` → `Name`.            |
| `tls_mode`      | `on`         | Режим TLS для qnetd (`on`, `off`, `required`).                            |
| `client_cert_required` | `true` | Требуются ли клиентские сертификаты у qnetd.                          |
| `sign_interval` | `10`         | Секунды между опросом новых запросов на подпись (0 = подписывать только при старте). |

## Подключение кластера PVE

Два способа подключения QDevice: **быстрый способ с SSH** и **ручной TLS-способ** (рекомендуется, если SSH к контейнеру add-on недоступен).

### 1. Быстрый способ (с SSH)

Выполните на **каждой** из двух нод PVE:

```sh
apt install corosync-qdevice
pvecm qdevice setup <IP_ХОМАШЕНТА>
```

`pvecm` сам:
- установит и настроит `corosync-qdevice`,
- подключится к qnetd на порт 5403,
- покажет отпечаток CA qnetd — сверьте его с отпечатком из лога дополнения,
- зарегистрирует QDevice в кластере.

Затем проверьте:

```sh
pvecm status
```

Должен появиться блок `Qdevice`, а голоса — включать голос устройства кворума.
Теперь при отказе одной из нод выжившая сохранит кворум, и HA-ресурсы
продолжат работать.

Отключить QDevice:

```sh
pvecm qdevice remove
```

### 2. Ручное TLS-настройка без SSH

Используйте этот метод, если вы не можете SSH-авторизоваться в контейнер
add-on, или если предпочитаете управлять сертификатами вручную.

**Предварительные требования:** дополнение запущено, и у вас есть доступ
к домашней папке Home Assistant `/config` (например, через Samba, add-on SSH
или редактор файлов). Вы должны уже получить CA-сертификат из лога
add-on (или из файла `/config/qnetd/qnetd-cacert.crt`).

**0. (ОПЦИОНАЛЬНО) Очистка остатков неудачной настройки** (уже висит
`Qdevice (votes 0)`):
```sh
pvecm qdevice remove
```
На обоих узлах PVE:
```sh
apt install corosync-qdevice
```

**1. Забрать CA с add-on.**
Из лога add-on (раздел QNetd CA certificate) или из файла
`/config/qnetd/qnetd-cacert.crt` сохранить CA в `/root/qnetd-cacert.crt`.

**2. На узле 1 создать запрос.**
Убедитесь, что имя кластера совпадает с `pvecm status` → `Name`
(по умолчанию `pve`):

```sh
corosync-qdevice-net-certutil -i -c /root/qnetd-cacert.crt
corosync-qdevice-net-certutil -r -n pve   # имя должно совпадать с cluster_name в add-on
```

Получится `/etc/corosync/qdevice/net/qdevice-net-node.crq`.

**3. Подписать запрос без SSH.**
Поместите запрос в папку, видимую add-on:

```sh
cp /etc/corosync/qdevice/net/qdevice-net-node.crq /config/qnetd/requests/pve-cluster.crq
```

Перезапустите add-on (не обязательно, но полезно, если `sign_interval` > 0):
```sh
ha restart corosync-qnetd
```

или дождитесь истечения `sign_interval` (по умолчанию 10 секунд).

Подписанный сертификат появится в логе add-on (раздел `Signed certificate for cluster 'pve'`) и в
`/config/qnetd/signed/cluster-pve.crt`.

**4. Узел 1 — импортировать.**
```sh
corosync-qdevice-net-certutil -M -c /root/cluster-pve.crt
```
Команда создаст `/etc/corosync/qdevice/net/nssdb/qdevice-net-node.p12` — это
общий cluster-сертификат с ключом.

**5. Узел 2 — импортировать CA и ключ.**
```sh
corosync-qdevice-net-certutil -i -c /root/qnetd-cacert.crt
corosync-qdevice-net-certutil -m -c /root/qdevice-net-node.p12
```

**6. Прописать qdevice в `/etc/pve/corosync.conf`** (файл общий для кластера).
В секцию `quorum { ... }` добавить:

```
quorum {
  provider: corosync_votequorum
  device {
    votes: 1
    model: net
    net {
      tls: required
      host: 192.168.33.7
      port: 5403
      algorithm: ffsplit
    }
  }
}
```
*Важно: `tls: required` соответствует опции `tls_mode: required` в add-on. Если оставили `tls_mode: on`, поставьте `tls: on` (или оставьте `required`, если хотите строгую проверку).*

**7. Применить и запустить на обоих узлах:**
```sh
corosync-cfgtool -R
systemctl enable --now corosync-qdevice
```

**8. Проверить:**
```sh
pvecm status
```
Ожидаем `Expected votes: 3`, `Total votes: 3`, `Qdevice (votes 1)`.

### 3. Быстрый способ после ручного TLS

После завершения шагов 1–8 выше SSH-метод также работает:

```sh
pvecm qdevice setup <IP_ХОМАШЕНТА>
```

---

## Данные о постоянном хранении

База NSS и сгенерированный CA хранятся в каталоге данных дополнения
(`/data/qnetd` внутри контейнера) и переживают перезапуски и обновления
дополнения. **Не стирайте данные дополнения**, если вы уже выполнили
ручную TLS-настройку выше — сертификаты кластера привязаны к CA, созданной
там. Если данные всё же стёрли — выполните ручную TLS-настройку заново
(на нодах PVE: `pvecm qdevice remove` затем шаги 1–8).

Обмененные сертификаты хранятся в домашней папке Home Assistant
(`/config/qnetd/`). Сохраните эту папку при переустановке Home Assistant.

## Безопасность

- qnetd работает по TLS (NSS) и по умолчанию требует клиентские
  сертификаты — ровно то, что `pvecm qdevice setup` (с SSH) или ручная
  процедура выше настраивает автоматически.
- Голос QDevice не передаёт данных кластера; он лишь отвечает на запросы
  голосования от corosync-qdevice. Пробрасывать порт 5403 наружу LAN
  не нужно и не рекомендуется.
- Если вы изменили `tls_mode: required`, qnetd **требует** валидный клиентский
  сертификат. Без него соединения отвергаются.

## Решение проблем

**`pvecm qdevice setup` зависает или отваливается по таймауту**
Проверьте доступность порта 5403 с ноды PVE: `nc -zv <IP_HA> 5403`.
Посмотрите лог дополнения — при настройках по умолчанию там видна каждая
попытка подключения.

**Ошибки TLS / сертификатов**
- Сертификаты кластера привязаны к CA, хранящейся в данных дополнения
  (или `/config/qnetd/`, если использовалась ручная TLS-настройка). Если вы
  стерли данные или переустановили дополнение с нуля, удалите конфигурацию
  QDevice на нодах (`pvecm qdevice remove`) и заново выполните ручную
  TLS-настройку.
- Если `tls_mode: required` задано в add-on, проверьте, что на нодах PVE
  импортирован валидный клиентский сертификат
  (`corosync-qdevice-net-certutil -M`).
- Несовпадение отпечатка: сравните отпечаток CA, напечатанный в логе
  add-on, с тем, что ожидает `pvecm qdevice setup` / ручная настройка. Если
  отличается — вы, вероятно, подключаетесь не к тому сервису на этом IP/порту.

**QDevice не видно в `pvecm status`**
- Убедитесь, что `tls: required` / `tls: on` в `/etc/pve/corosync.conf`
  соответствует опции `tls_mode` в add-on.
- Проверьте, что служба активна: `systemctl status corosync-qdevice`.
- Убедитесь, что секция `quorum.device.net` в `/etc/pve/corosync.conf`
  имеет совпадающий `host`, `port` и `algorithm`.

**Интервал подписи не работает**
- `sign_interval: 0` означает, что подпись происходит только при старте add-on.
- Задайте `sign_interval` > 0 для периодического опроса `/config/qnetd/requests/`.
- После подписи файл `.crq` переименовывается в `.crq.signed` — удалите
  суффикс или удалите файл, чтобы подать новый запрос.

**FAQ: Почему без SSH?**
- `pvecm qdevice setup` пытается SSH-авторизоваться в контейнер add-on для
  копирования сертификатов. Это add-on использует домашнюю папку Home Assistant
  (`/config`) для обмена файлами вместо SSH. Сертификаты выбрасывайте в
  `/config/qnetd/requests/`, а подписанные ответы появляются в
  `/config/qnetd/signed/` и в логе add-on.

[amd64-shield]: https://img.shields.io/badge/amd64-yes-green.svg
[aarch64-shield]: https://img.shields.io/badge/aarch64-yes-green.svg
[armv7-shield]: https://img.shields.io/badge/armv7-yes-green.svg
[armhf-shield]: https://img.shields.io/badge/armhf-yes-green.svg
[i386-shield]: https://img.shields.io/badge/i386-yes-green.svg
