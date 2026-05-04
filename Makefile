# =============================================================================
# makefile для driver helper - мини ос для диагностики оборудования
# =============================================================================

# настройки компилятора и линкера
nasm = nasm
qemu = qemu-system-x86_64
grub_mkrescue = grub-mkrescue
xorriso = xorriso

# флаги nasm
nasm_flags = -f bin
nasm_elf_flags = -f elf64

# директории
boot_dir = bootloader
kernel32_dir = kernel32
kernel64_dir = kernel64
build_dir = build
iso_dir = iso
grub_dir = $(iso_dir)/boot/grub

# целевые файлы
boot_bin = $(build_dir)/boot.bin
stage2_bin = $(build_dir)/stage2.bin
kernel32_bin = $(build_dir)/kernel32.bin
kernel64_bin = $(build_dir)/kernel64.bin
kernel64_enhanced = $(build_dir)/kernel64_enhanced.bin
kernel64_elf = $(build_dir)/kernel64.elf
disk_img = $(build_dir)/driver_helper.img
iso_img = $(build_dir)/driver_helper.iso

# linux kernel module
lkm_dir = driver_module
lkm_obj = $(build_dir)/driverhelper.ko

# windows driver
win_driver_dir = windows_driver
win_driver_obj = $(build_dir)/driverhelper.sys

# размеры в секторах (512 байт)
stage1_sectors = 1
stage2_sectors = 16
kernel32_sectors = 64
kernel64_sectors = 64
kernel64_enhanced_sectors = 128

total_sectors = 256
disk_size = $(shell echo $$(( $(total_sectors) * 512 )))

# =============================================================================
# основные цели
# =============================================================================

.PHONY: all clean iso iso-grub lkm windows-driver help

# основная цель - iso и драйверы
all: $(iso_img) lkm

# только образ диска (legacy)
legacy: $(disk_img)

# все драйверы
drivers: lkm windows-driver

# создание директории build
$(build_dir):
	mkdir -p $(build_dir)

# =============================================================================
# компиляция загрузчика
# =============================================================================

# stage1 - boot sector (512 байт)
$(boot_bin): $(boot_dir)/stage1.asm | $(build_dir)
	@echo "сборка stage1 (boot sector)..."
	$(nasm) $(nasm_flags) $< -o $@
	@echo "проверка размера stage1..."
	@test $$(stat -f%z $@ 2>/dev/null || stat -c%s $@) -eq 512 || \
		(echo "ошибка: stage1 должен быть ровно 512 байт"; exit 1)

# stage2 - вторичный загрузчик (8kb = 16 секторов)
$(build_dir)/stage2.bin: $(boot_dir)/stage2.asm | $(build_dir)
	@echo "сборка stage2..."
	$(nasm) $(nasm_flags) $< -o $@
	@echo "проверка размера stage2..."
	@test $$(stat -f%z $@ 2>/dev/null || stat -c%s $@) -eq 8192 || \
		(echo "ошибка: stage2 должен быть ровно 8192 байта (16 секторов)"; exit 1)

# =============================================================================
# компиляция ядер
# =============================================================================

# 32-битное ядро (32kb = 64 сектора)
$(kernel32_bin): $(kernel32_dir)/kernel32.asm | $(build_dir)
	@echo "сборка 32-битного ядра..."
	$(nasm) $(nasm_flags) $< -o $@
	@echo "проверка размера kernel32..."
	@test $$(stat -f%z $@ 2>/dev/null || stat -c%s $@) -le 65536 || \
		(echo "ошибка: kernel32 не должен превышать 65536 байт (128 секторов)"; exit 1)

# 64-битное ядро (32kb = 64 сектора)
$(kernel64_bin): $(kernel64_dir)/kernel64.asm | $(build_dir)
	@echo "сборка 64-битного ядра..."
	$(nasm) $(nasm_flags) $< -o $@
	@echo "проверка размера kernel64..."
	@test $$(stat -f%z $@ 2>/dev/null || stat -c%s $@) -le 65536 || \
		(echo "ошибка: kernel64 не должен превышать 65536 байт (128 секторов)"; exit 1)

# =============================================================================
# создание образа диска
# =============================================================================

$(disk_img): $(boot_bin) $(build_dir)/stage2.bin $(kernel32_bin) $(kernel64_bin)
	@echo "создание образа диска $(disk_img)..."
	# создание пустого образа
	dd if=/dev/zero of=$@ bs=512 count=$(total_sectors) status=none
	# запись stage1 (boot sector) в сектор 0
	dd if=$(boot_bin) of=$@ bs=512 count=1 conv=notrunc status=none
	# запись stage2 в сектора 1-16
	dd if=$(build_dir)/stage2.bin of=$@ bs=512 seek=1 conv=notrunc status=none
	# запись 32-битного ядра в сектора 17-80
	dd if=$(kernel32_bin) of=$@ bs=512 seek=17 conv=notrunc status=none
	# запись 64-битного ядра в сектора 81-144
	dd if=$(kernel64_bin) of=$@ bs=512 seek=81 conv=notrunc status=none
	@echo "образ диска создан: $@"
	@echo "размер: $$(stat -f%z $@ 2>/dev/null || stat -c%s $@) байт"

# =============================================================================
# компиляция расширенного ядра
# =============================================================================

$(kernel64_enhanced): $(kernel64_dir)/kernel64_iso.asm | $(build_dir)
	@echo "сборка 64-битного ядра для iso..."
	$(nasm) $(nasm_flags) $< -o $@
	@echo "готово: $@"

# =============================================================================
# создание iso образа с grub2 (multiboot2)
# =============================================================================

iso: $(iso_img)

$(iso_img): $(kernel64_enhanced) $(kernel32_bin)
	@echo "создание iso образа с grub2..."
	@mkdir -p $(grub_dir)
	@cp $(kernel64_enhanced) $(iso_dir)/boot/kernel64.bin
	@cp $(kernel32_bin) $(iso_dir)/boot/kernel32.bin
	@echo 'set timeout=10' > $(grub_dir)/grub.cfg
	@echo 'set default=0' >> $(grub_dir)/grub.cfg
	@echo '' >> $(grub_dir)/grub.cfg
	@echo 'menuentry "driver helper v2.0 (64-bit enhanced)" {' >> $(grub_dir)/grub.cfg
	@echo '    multiboot2 /boot/kernel64.bin' >> $(grub_dir)/grub.cfg
	@echo '    boot' >> $(grub_dir)/grub.cfg
	@echo '}' >> $(grub_dir)/grub.cfg
	@echo '' >> $(grub_dir)/grub.cfg
	@echo 'menuentry "driver helper v1.0 (32-bit legacy)" {' >> $(grub_dir)/grub.cfg
	@echo '    multiboot2 /boot/kernel32.bin' >> $(grub_dir)/grub.cfg
	@echo '    boot' >> $(grub_dir)/grub.cfg
	@echo '}' >> $(grub_dir)/grub.cfg
	@echo '' >> $(grub_dir)/grub.cfg
	@echo 'menuentry "загрузка с диска (floppy)" {' >> $(grub_dir)/grub.cfg
	@echo '    linux16 /boot/kernel64.bin' >> $(grub_dir)/grub.cfg
	@echo '}' >> $(grub_dir)/grub.cfg
	@if command -v $(grub_mkrescue) >/dev/null 2>&1; then \
		echo "используется $(grub_mkrescue)..."; \
		$(grub_mkrescue) -o $@ $(iso_dir) --modules="multiboot2 multiboot" 2>/dev/null || \
		$(grub_mkrescue) -o $@ $(iso_dir) 2>/dev/null; \
	elif command -v grub2-mkrescue >/dev/null 2>&1; then \
		echo "используется grub2-mkrescue..."; \
		grub2-mkrescue -o $@ $(iso_dir) 2>/dev/null; \
	elif command -v $(xorriso) >/dev/null 2>&1; then \
		echo "используется xorriso..."; \
		$(xorriso) -as mkisofs -r -V 'driver helper' \
			-o $@ \
			-J -joliet-long -no-emul-boot \
			-boot-load-size 4 -boot-info-table \
			--eltorito-boot boot/grub/grub.img \
			--grub2-mbr /usr/lib/grub/i386-pc/boot_hybrid.img \
			--modules="part_msdos part_gpt fat multiboot multiboot2" \
			$(iso_dir) 2>/dev/null || \
		$(xorriso) -as mkisofs -r -V 'driver helper' -o $@ $(iso_dir); \
	else \
		echo "предупреждение: grub-mkrescue или xorriso не найдены"; \
		echo "установите: sudo apt-get install grub-common xorriso"; \
		exit 1; \
	fi
	@echo "iso образ создан: $@"
	@echo "размер: $$(stat -c%s $@ 2>/dev/null || stat -f%z $@) байт"

# =============================================================================
# linux kernel module (драйвер)
# =============================================================================

lkm: $(lkm_obj)
	@echo "linux kernel module готов: $(lkm_obj)"

$(lkm_obj): $(lkm_dir)/driverhelper.c | $(build_dir)
	@echo "сборка linux kernel module..."
	@if [ ! -d "$(lkm_dir)" ]; then \
		echo "создание директории для модуля..."; \
		mkdir -p $(lkm_dir); \
	fi
	@if [ -f "$(lkm_dir)/Makefile" ]; then \
		$(MAKE) -C $(lkm_dir) M=$(PWD)/$(lkm_dir) modules; \
		cp $(lkm_dir)/driverhelper.ko $(build_dir)/; \
	else \
		echo "предупреждение: Makefile для модуля не найден"; \
		echo "создайте Makefile в $(lkm_dir)/"; \
	fi

# создание исходников модуля если их нет
gen-lkm-src:
	@mkdir -p $(lkm_dir)
	@echo '#include <linux/module.h>' > $(lkm_dir)/driverhelper.c
	@echo '#include <linux/kernel.h>' >> $(lkm_dir)/driverhelper.c
	@echo '#include <linux/init.h>' >> $(lkm_dir)/driverhelper.c
	@echo '#include <linux/pci.h>' >> $(lkm_dir)/driverhelper.c
	@echo '#include <linux/acpi.h>' >> $(lkm_dir)/driverhelper.c
	@echo '#include <linux/smp.h>' >> $(lkm_dir)/driverhelper.c
	@echo '' >> $(lkm_dir)/driverhelper.c
	@echo 'MODULE_LICENSE("GPL");' >> $(lkm_dir)/driverhelper.c
	@echo 'MODULE_AUTHOR("driver helper");' >> $(lkm_dir)/driverhelper.c
	@echo 'MODULE_DESCRIPTION("diagnostic driver for hardware testing");' >> $(lkm_dir)/driverhelper.c
	@echo '' >> $(lkm_dir)/driverhelper.c
	@echo 'static int __init driverhelper_init(void) {' >> $(lkm_dir)/driverhelper.c
	@echo '    printk(KERN_INFO "driver helper: module loaded\\n");' >> $(lkm_dir)/driverhelper.c
	@echo '    return 0;' >> $(lkm_dir)/driverhelper.c
	@echo '}' >> $(lkm_dir)/driverhelper.c
	@echo '' >> $(lkm_dir)/driverhelper.c
	@echo 'static void __exit driverhelper_exit(void) {' >> $(lkm_dir)/driverhelper.c
	@echo '    printk(KERN_INFO "driver helper: module unloaded\\n");' >> $(lkm_dir)/driverhelper.c
	@echo '}' >> $(lkm_dir)/driverhelper.c
	@echo '' >> $(lkm_dir)/driverhelper.c
	@echo 'module_init(driverhelper_init);' >> $(lkm_dir)/driverhelper.c
	@echo 'module_exit(driverhelper_exit);' >> $(lkm_dir)/driverhelper.c
	@echo '' >> $(lkm_dir)/Makefile
	@echo 'obj-m += driverhelper.o' >> $(lkm_dir)/Makefile
	@echo '' >> $(lkm_dir)/Makefile
	@echo 'KDIR ?= /lib/modules/$(shell uname -r)/build' >> $(lkm_dir)/Makefile
	@echo '' >> $(lkm_dir)/Makefile
	@echo 'all:' >> $(lkm_dir)/Makefile
	@echo '	make -C $(KDIR) M=$(PWD) modules' >> $(lkm_dir)/Makefile
	@echo '' >> $(lkm_dir)/Makefile
	@echo 'clean:' >> $(lkm_dir)/Makefile
	@echo '	make -C $(KDIR) M=$(PWD) clean' >> $(lkm_dir)/Makefile
	@echo "исходники модуля созданы в $(lkm_dir)/"

# =============================================================================
# windows driver
# =============================================================================

windows-driver:
	@echo "=========================================="
	@echo "сборка windows driver:"
	@echo "  для windows xp-11 используйте visual studio"
	@echo "  или windows driver kit (wdk)"
	@echo ""
	@echo "файлы драйвера в $(win_driver_dir)/:"
	@echo "  driverhelper_wdm.c  - исходный код"
	@echo "  driverhelper.inf    - inf файл установки"
	@echo "  Sources             - для xp ddk"
	@echo "  Makefile            - для wdk"
	@echo "=========================================="
	@echo ""
	@echo "для сборки в visual studio:"
	@echo "  1. создайте new project -> wdm driver"
	@echo "  2. добавьте driverhelper_wdm.c"
	@echo "  3. соберите для x86/x64"
	@echo ""
	@echo "для установки (администратор):"
	@echo "  rundll32 setupapi.dll,InstallHinfSection DefaultInstall 132 .\\$(win_driver_dir)\\driverhelper.inf"
	@echo "  или: pnputil /add-driver $(win_driver_dir)/driverhelper.inf /install"

# копирование windows driver в build
$(win_driver_obj): $(win_driver_dir)/driverhelper_wdm.c $(win_driver_dir)/driverhelper.inf
	@echo "подготовка windows driver..."
	@mkdir -p $(build_dir)/windows_driver
	@cp $(win_driver_dir)/driverhelper_wdm.c $(build_dir)/windows_driver/
	@cp $(win_driver_dir)/driverhelper.inf $(build_dir)/windows_driver/
	@cp $(win_driver_dir)/Makefile $(build_dir)/windows_driver/
	@cp $(win_driver_dir)/Sources $(build_dir)/windows_driver/
	@echo "windows driver файлы подготовлены в $(build_dir)/windows_driver/"

# =============================================================================
# запуск в qemu
# =============================================================================

# запуск с автоопределением (64-bit если поддерживается)
run: $(disk_img)
	@echo "запуск driver helper в qemu (64-bit)..."
	$(qemu) -drive format=raw,file=$(disk_img) -m 256 -cpu host -enable-kvm 2>/dev/null || \
	$(qemu) -drive format=raw,file=$(disk_img) -m 256

# запуск 32-битной версии
run32: $(disk_img)
	@echo "запуск driver helper (32-bit)..."
	$(qemu) -drive format=raw,file=$(disk_img) -m 256 -cpu pentium3

# запуск 64-битной версии
run64: $(disk_img)
	@echo "запуск driver helper (64-bit)..."
	$(qemu) -drive format=raw,file=$(disk_img) -m 256 -cpu qemu64

# отладочный режим
debug: $(disk_img)
	@echo "запуск в отладочном режиме..."
	$(qemu) -drive format=raw,file=$(disk_img) -m 256 -s -S &
	@echo "qemu запущен в режиме ожидания gdb подключения на localhost:1234"
	@echo "для подключения: gdb -ex 'target remote localhost:1234'"

# =============================================================================
# очистка
# =============================================================================

clean:
	@echo "очистка..."
	rm -rf $(build_dir) $(iso_dir)/boot
	rm -f $(iso_img)
	@echo "готово"

# =============================================================================
# проверка зависимостей
# =============================================================================

check:
	@echo "проверка зависимостей..."
	@which $(nasm) > /dev/null 2>&1 || (echo "ошибка: nasm не найден. установите: sudo apt-get install nasm"; exit 1)
	@echo "nasm: $$(nasm -v | head -1)"
	@which $(qemu) > /dev/null 2>&1 || (echo "предупреждение: qemu не найден. для запуска установите: sudo apt-get install qemu-system-x86"; exit 0)
	@echo "qemu: $$($(qemu) --version | head -1)"
	@echo "все зависимости в порядке"

# =============================================================================
# справка
# =============================================================================

help:
	@echo "доступные цели:"
	@echo "  make all            - собрать iso и linux драйвер"
	@echo "  make iso            - создать iso образ с grub2"
	@echo "  make legacy         - собрать legacy образ диска"
	@echo "  make lkm            - собрать linux kernel module"
	@echo "  make windows-driver - показать инструкции windows driver"
	@echo "  make drivers        - собрать все драйверы"
	@echo "  make clean          - очистить все собранные файлы"
	@echo "  make check          - проверить зависимости"
	@echo "  make help           - показать эту справку"

# запуск iso в qemu
run-iso: $(iso_img)
	@echo "запуск iso образа в qemu..."
	$(qemu) -cdrom $(iso_img) -m 256 -boot d -cpu host -enable-kvm 2>/dev/null || \
	$(qemu) -cdrom $(iso_img) -m 256 -boot d

# установка модуля
install-lkm: $(lkm_obj)
	@echo "установка kernel module..."
	sudo insmod $(lkm_obj) || echo "не удалось загрузить модуль"

# удаление модуля
remove-lkm:
	@echo "удаление kernel module..."
	sudo rmmod driverhelper || echo "модуль не загружен"
