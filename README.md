# driver helper - мини ос и драйверы для диагностики оборудования

миниатюрная операционная система на ассемблере и драйверы для диагностики компьютерного оборудования. поддерживает 32/64-битные системы x86/x64, linux и windows (xp-11).

## формы поставки

| формат | описание | платформа |
|--------|----------|-----------|
| **iso образ** | загрузочный cd/usb с mini-os | x86/x64 bare metal |
| **linux driver** | kernel module (.ko) | linux 2.6+ |
| **windows driver** | wdm driver (.sys) | windows xp - windows 11 |

## функциональность

### mini-os (iso образ)
- **cpu** - информация о процессоре (vendor, brand, частота tsc)
- **память** - тесты walking ones, checkerboard, карта памяти
- **дисплей** - тесты цветов, границ экрана
- **клавиатура** - проверка регистрации нажатий
- **мышь** - инициализация ps/2 мыши
- **pci** - сканирование всех pci-устройств
- **таймеры** - pit, tsc калибровка
- **acpi** - парсинг fadt, адреса pm блоков
- **батарея** - уровень заряда через acpi
- **вентиляция** - информация о вентиляторах

### драйверы (linux/windows)
- **pci scan** - список всех pci-устройств
- **cpu info** - vendor, brand, флаги
- **memory info** - общая/доступная память
- **acpi info** - таблицы fadt, поддержка сна (s0-s5)
- **battery info** - уровень заряда, статус
- **thermal info** - температурные зоны

## архитектура

```
┌─────────────────────────────────────────────────────────────┐
│                         ядро (64-bit)                       │
│  - тест дисплея    - тест звука       - тест батареи       │
│  - тест клавиатуры - тест мыши        - тест вентиляции   │
├─────────────────────────────────────────────────────────────┤
│                         ядро (32-bit)                       │
│  (аналогичный функционал для legacy систем)                │
├─────────────────────────────────────────────────────────────┤
│                      загрузчик stage2                       │
│  - определение памяти (e820)                               │
│  - проверка cpuid и long mode                              │
│  - переключение в 32/64-bit режим                          │
├─────────────────────────────────────────────────────────────┤
│                      загрузчик stage1                       │
│  - boot sector (512 байт)                                  │
│  - загрузка stage2 через int 13h                           │
└─────────────────────────────────────────────────────────────┘
```

## требования

### для сборки:
- nasm (netwide assembler)
- make
- dd (стандартная утилита unix)

### для запуска:
- qemu-system-x86_64 (рекомендуется для тестирования)
- или физический компьютер/виртуальная машина

## установка зависимостей (ubuntu/debian)

```bash
sudo apt-get update
sudo apt-get install nasm make qemu-system-x86
```

## сборка проекта

### требования для сборки

#### для mini-os (iso образ):
- **nasm** (netwide assembler) - компилятор ассемблера
- **make** - система сборки
- **grub-mkrescue** + **xorriso** (опционально) - для создания загрузочного iso
- **qemu-system-x86_64** (опционально) - для тестирования

#### для linux driver:
- **gcc** - компилятор
- **make**
- **linux-headers** - заголовочные файлы ядра (для вашей версии)
- **sudo** - для установки модуля

#### для windows driver:
- **visual studio 2019/2022** с workload "development for c++"
- **windows driver kit (wdk)** - для вашей версии windows

### установка зависимостей (ubuntu/debian)

```bash
# базовые зависимости для mini-os
sudo apt-get update
sudo apt-get install nasm make qemu-system-x86

# для загрузочного iso (опционально)
sudo apt-get install grub-common xorriso

# для linux driver
sudo apt-get install build-essential linux-headers-$(uname -r)

# проверка установки
nasm -v           # должно показать версию nasm
make --version    # версия make
qemu-system-x86_64 --version  # версия qemu
```

### 1. сборка mini-os (iso образ)

#### быстрая сборка
```bash
cd driver-helper

# базовая сборка (iso + linux драйвер)
make

# или только iso
make iso
```

#### что собирается
```
build/
├── driver_helper.iso      - iso образ с ядрами
├── kernel32.bin          - 32-битное ядро (35kb)
└── kernel64_enhanced.bin - 64-битное ядро (32kb, multiboot2)
```

#### ручная сборка ядер (без make)
```bash
# собрать 32-битное ядро
nasm -f bin kernel32/kernel32.asm -o build/kernel32.bin

# собрать 64-битное ядро (multiboot2)
nasm -f bin kernel64/kernel64_iso.asm -o build/kernel64_enhanced.bin

# создать iso вручную
mkdir -p iso/boot/grub
cp build/kernel64_enhanced.bin iso/boot/kernel64.bin
cp build/kernel32.bin iso/boot/kernel32.bin

# создать grub.cfg
cat > iso/boot/grub/grub.cfg << 'EOF'
set timeout=10
set default=0

menuentry "driver helper v2.0 (64-bit)" {
    multiboot2 /boot/kernel64.bin
    boot
}

menuentry "driver helper v1.0 (32-bit)" {
    multiboot2 /boot/kernel32.bin
    boot
}
EOF

# создать iso (если есть xorriso)
grub-mkrescue -o build/driver_helper.iso iso

# или использовать genisoimage
# genisoimage -r -V "Driver Helper" -o build/driver_helper.iso iso
```

#### тестирование в qemu (без записи на флешку)
```bash
# запуск 64-битного ядра напрямую через multiboot2
qemu-system-x86_64 -kernel build/kernel64_enhanced.bin -m 256

# запуск 32-битного ядра
qemu-system-x86_64 -kernel build/kernel32.bin -m 256 -cpu pentium3

# запуск iso образа (если собран загрузочный iso)
qemu-system-x86_64 -cdrom build/driver_helper.iso -m 256 -boot d
```

#### запись на usb/cd
```bash
# на linux - запись iso на usb флешку
sudo dd if=build/driver_helper.iso of=/dev/sdX bs=4M status=progress
sync

# замените /dev/sdX на ваше устройство (проверьте через lsblk)
# внимание! все данные на флешке будут уничтожены

# на windows - используйте rufus или etcher
```

### 2. сборка linux kernel module

#### автоматическая сборка
```bash
cd driver-helper

# собрать модуль
make lkm

# результат: build/driverhelper.ko
```

#### ручная сборка
```bash
cd driver_module

# собрать модуль
make

# или явно:
make -C /lib/modules/$(uname -r)/build M=$(pwd) modules

# результат: driverhelper.ko
```

#### установка и использование
```bash
# загрузить модуль (требуется root)
sudo insmod driverhelper.ko

# проверить, что модуль загружен
lsmod | grep driverhelper

# прочитать отчёт о системе
cat /proc/driverhelper

# выгрузить модуль
sudo rmmod driverhelper

# просмотр логов (если что-то пошло не так)
dmesg | tail -20
```

#### структура модуля
```
driver_module/
├── driverhelper.c    - исходный код на c
├── Makefile         - makefile для сборки
└── driverhelper.ko  - скомпилированный модуль (после сборки)
```

### 3. сборка windows driver

#### подготовка окружения

**windows driver kit (wdk):**
- скачайте wdk для вашей версии windows с сайта microsoft
- для windows 10/11: wdk 10
- для windows 7/8: wdk 8.1
- для windows xp: windows xp ddk (устаревший)

**visual studio:**
- установите visual studio 2019 или 2022
- при установке выберите workload "desktop development with c++"
- убедитесь, что установлены компоненты для разработки драйверов

#### сборка через visual studio

```
1. откройте visual studio
2. file -> new -> project
3. выберите "kernel mode driver, empty (wdm)"
4. назовите проект "driverhelper"
5. нажмите create
6. в solution explorer добавьте существующий файл:
   - правый клик на project -> add -> existing item
   - выберите windows_driver/driverhelper_wdm.c
7. удалите автоматически созданные файлы (не нужны)
8. выберите конфигурацию:
   - platform: x64 (или x86 для 32-бит)
   - configuration: release
9. build -> build solution (ctrl+shift+b)
10. результат: driverhelper.sys в папке x64/release/
```

#### альтернативная сборка через wdk build environment

```cmd
# откройте "developer command prompt for vs" от имени администратора
# или "wdk build environment"

cd driver-helper\windows_driver

# для x64
build -ceZ

# для x86
build -ceZ /x86

# результат: obj\driverhelper.sys
```

#### установка драйвера

**способ 1: через inf файл (рекомендуется)**
```cmd
# откройте command prompt от имени администратора

# перейдите в папку с драйвером
cd driver-helper\windows_driver

# установите драйвер
rundll32 setupapi.dll,InstallHinfSection DefaultInstall 132 .\driverhelper.inf

# или для windows 7+:
pnputil /add-driver driverhelper.inf /install
```

**способ 2: ручная установка**
```cmd
# откройте device manager
# выберите action -> add legacy hardware
# выберите "install the hardware that i manually select"
# выберите "have disk" и укажите путь к driverhelper.inf
```

**способ 3: через командную строку**
```cmd
# создать сервис
sc create driverhelper type= kernel start= demand binPath= C:\path\to\driverhelper.sys

# запустить драйвер
sc start driverhelper

# остановить
sc stop driverhelper

# удалить сервис
sc delete driverhelper
```

#### использование windows driver

```cmd
# чтение отчёта о системе (требует прав администратора)
type \\.\driverhelper

# или через программу на c/c#/etc с CreateFile/ReadFile
# используйте имя устройства \\.\driverhelper
```

#### структура windows driver
```
windows_driver/
├── driverhelper_wdm.c   - исходный код на c
├── driverhelper.inf     - inf файл установки
├── Sources              - для старого ddk
└── Makefile             - для wdk
```

### полная сборка всех компонентов

```bash
cd driver-helper

# собрать всё (iso + linux драйвер)
make all

# собрать все драйверы (linux + windows инструкции)
make drivers

# показать все доступные цели
make help
```

### устранение неполадок

#### ошибка: nasm not found
```bash
# ubuntu/debian
sudo apt-get install nasm

# fedora/rhel
sudo dnf install nasm

# arch
sudo pacman -S nasm
```

#### ошибка: linux headers not found (при сборке lkm)
```bash
# установите заголовки ядра
sudo apt-get install linux-headers-$(uname -r)

# если не помогло, попробуйте generic
sudo apt-get install linux-headers-generic
```

#### ошибка: grub-mkrescue failed (xorriso not found)
```bash
# установите xorriso
sudo apt-get install xorriso

# или используйте qemu напрямую без iso
qemu-system-x86_64 -kernel build/kernel64_enhanced.bin -m 256
```

#### ошибка: permission denied при insmod
```bash
# используйте sudo
sudo insmod driverhelper.ko

# или перейдите в root
su -
insmod driverhelper.ko
```

#### ошибка: windows driver не устанавливается
- убедитесь, что включен тестовый режим: `bcdedit /set testsigning on`
- или подпишите драйвер сертификатом
- для windows 10/11 требуется secure boot отключен или подписанный драйвер

## запуск mini-os

### в qemu (рекомендуется):

```bash
# автоматический выбор режима (64-bit если доступно)
make run

# явно 32-битный режим
make run32

# явно 64-битный режим
make run64

# отладочный режим (с gdb)
make debug
```

### запуск на физическом оборудовании (iso образ):

**внимание!** система работает напрямую с оборудованием. используйте с осторожностью.

**требования:**
- компьютер с поддержкой legacy bios (uefi не поддерживается)
- usb флешка или cd/dvd
- secure boot должен быть отключен в настройках bios

**подготовка usb флешки:**

способ 1: запись iso на флешку (linux):
```bash
# найдите вашу флешку
lsblk

# запишите iso (замените /dev/sdX на вашу флешку!)
sudo dd if=build/driver_helper.iso of=/dev/sdX bs=4M status=progress
sync

# внимание: все данные на флешке будут уничтожены!
```

способ 2: использование rufus (windows):
1. скачайте [rufus](https://rufus.ie)
2. выберите флешку
3. выберите образ `build/driver_helper.iso`
4. схема разделов: mbr (для bios)
5. нажмите "start"

способ 3: использование balenaetcher (cross-platform):
1. скачайте [balenaetcher](https://www.balena.io/etcher/)
2. выберите образ и флешку
3. нажмите "flash"

**загрузка:**
1. вставьте флешку в компьютер
2. перезагрузите компьютер
3. войдите в boot menu (обычно f12, f11, esc или f2)
4. выберите загрузку с usb/cd
5. в меню grub выберите версию (64-bit или 32-bit)
6. система автоматически запустит тесты

**в bios/uefi настройках:**
- включите "legacy boot" или "csm" (compatibility support module)
- отключите "secure boot"
- установите приоритет загрузки с usb/cd

**примечание:** на некоторых системах с чистым uefi (без csm) загрузка может не работать. используйте qemu или системы с legacy bios.

## структура проекта

```
driver-helper/
├── bootloader/              # загрузчик
│   ├── stage1.asm         # boot sector (16-bit)
│   └── stage2.asm         # вторичный загрузчик (16/32/64-bit)
├── kernel32/               # 32-битное ядро
│   └── kernel32.asm       # основной код
├── kernel64/               # 64-битное ядро
│   ├── kernel64.asm       # оригинальное ядро
│   ├── kernel64_enhanced.asm  # расширенное v2.0 (multiboot2)
│   └── kernel64_core.asm  # базовые процедуры
├── driver_module/          # linux kernel module
│   ├── driverhelper.c     # исходный код
│   └── Makefile           # сборка lkm
├── windows_driver/       # windows wdm driver
│   ├── driverhelper_wdm.c   # исходный код
│   ├── driverhelper.inf     # inf файл установки
│   ├── Sources              # для xp ddk
│   └── Makefile             # для wdk
├── include/                # заголовочные файлы
├── build/                  # директория сборки
├── iso/                    # файлы для iso образа
├── Makefile                # основная система сборки
└── README.md               # этот файл
```

## технические детали

### загрузчик
- **stage1**: 512 байт, загружается bios по адресу 0x7c00
- **stage2**: 8kb, загружается в 0x8000, определяет режим работы

### ядро 32-bit
- загружается по адресу 0x10000 (64kb)
- защищённый режим (protected mode)
- базовая память до 4gb доступна

### ядро 64-bit
- загружается по адресу 0x100000 (1mb)
- long mode (64-bit режим)
- поддержка 64-битных регистров
- улучшенная производительность

### порядок загрузки
1. bios загружает stage1 (boot sector)
2. stage1 загружает stage2 (sectors 1-16)
3. stage2 определяет поддержку long mode (cpuid)
4. если long mode доступен:
   - загружается kernel64 (sectors 81-144)
   - настраивается paging (pae)
   - переход в long mode
5. если long mode недоступен:
   - загружается kernel32 (sectors 17-80)
   - переход в protected mode
6. ядро выполняет последовательно все тесты
7. вывод итогового отчёта

## формат отчёта

после прохождения всех тестов система выводит:

```
=== итоговый отчёт диагностики ===
------------------------------------
дисплей:    исправно
клавиатура: исправно
мышь:       исправно
звук:       исправно
батарея:    неисправно - батарея отсутствует
вентиляция: исправно
------------------------------------
```

управление:
- **esc** - выключение системы (acpi)
- **любая другая клавиша** - перезагрузка

## ограничения и известные проблемы

- нет поддержки uefi (только legacy bios)
- ограниченная поддержка usb клавиатур/мышей (только ps/2)
- упрощённая реализация acpi/smbios
- нет драйверов для конкретных моделей оборудования

## лицензия

mit license - свободное использование, модификация и распространение.

## автор

создан как учебный проект для изучения низкоуровневого программирования и архитектуры x86/x64.
