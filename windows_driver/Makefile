# makefile для windows driver
# поддерживает сборку через wdk (windows driver kit)
# совместимость: windows xp - windows 11

# настройки
DRIVER_NAME = driverhelper
SOURCES = driverhelper_wdm.c

# определение архитектуры
!IF "$(CPU)" == "AMD64"
ARCH = x64
!ELSE
ARCH = x86
!ENDIF

# пути (по умолчанию, можно переопределить)
WDK_PATH = C:\Program Files (x86)\Windows Kits\10
DDK_PATH = C:\WinDDK\7600.16385.1

# выбор ddk/wdk
!IF EXISTS("$(WDK_PATH)")
BUILD_ENV = wdk
!ELSEIF EXISTS("$(DDK_PATH)")
BUILD_ENV = ddk
!ELSE
BUILD_ENV = unknown
!ENDIF

# цели
all: check-env build

check-env:
	@if "$(BUILD_ENV)" == "unknown" \
		echo "ошибка: wdk или ddk не найдены!"
	@if "$(BUILD_ENV)" == "unknown" \
		echo "установите windows driver kit или укажите путь в makefile"
	@if "$(BUILD_ENV)" == "unknown" \
		exit 1
	@echo "найден: $(BUILD_ENV)"

# сборка через wdk (windows 7-11)
wdk-build:
	@echo "сборка через wdk для $(ARCH)..."
	"$(WDK_PATH)\bin\$(ARCH)\stampinf.exe" -f driverhelper.inf -d * -v * -k 1.9
	"$(WDK_PATH)\Tools\build.exe" -w -e -nmake -f Makefile

# сборка через ddk (windows xp-7)
ddk-build:
	@echo "сборка через ddk для $(ARCH)..."
	build -ceZ

# выбор метода сборки
!IF "$(BUILD_ENV)" == "wdk"
build: wdk-build
!ELSE
build: ddk-build
!ENDIF

# очистка
clean:
	@if exist obj rmdir /s /q obj
	@if exist $(DRIVER_NAME).sys del $(DRIVER_NAME).sys
	@if exist $(DRIVER_NAME).pdb del $(DRIVER_NAME).pdb
	@if exist $(DRIVER_NAME).inf del $(DRIVER_NAME).inf
	@echo "очистка завершена"

# установка драйвера (требуются права администратора)
install: build
	@echo "установка драйвера..."
	sc create driverhelper type= kernel start= demand binPath= "$(DRIVER_NAME).sys"
	sc start driverhelper

# удаление драйвера
uninstall:
	@echo "удаление драйвера..."
	sc stop driverhelper
	sc delete driverhelper

# тестирование
test:
	@echo "тестирование драйвера..."
	type \\.\driverhelper

# справка
help:
	@echo "цели:"
	@echo "  nmake all      - проверка окружения и сборка"
	@echo "  nmake build    - собрать драйвер"
	@echo "  nmake clean    - очистить файлы сборки"
	@echo "  nmake install  - установить и запустить драйвер (админ)"
	@echo "  nmake uninstall- остановить и удалить драйвер (админ)"
	@echo "  nmake help     - эта справка"
	@echo ""
	@echo "переменные:"
	@echo "  WDK_PATH - путь к windows driver kit (по умолчанию: $(WDK_PATH))"
	@echo "  DDK_PATH - путь к windows ddk (по умолчанию: $(DDK_PATH))"
	@echo "  CPU      - архитектура (x86 или AMD64)"
