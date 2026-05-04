# makefile для linux kernel module driverhelper

obj-m += driverhelper.o

KDIR ?= /lib/modules/$(shell uname -r)/build
PWD := $(shell pwd)

all:
	$(MAKE) -C $(KDIR) M=$(PWD) modules

clean:
	$(MAKE) -C $(KDIR) M=$(PWD) clean

install:
	sudo insmod driverhelper.ko

remove:
	sudo rmmod driverhelper

reload: remove install

help:
	@echo "цели:"
	@echo "  make all     - собрать модуль"
	@echo "  make clean   - очистить"
	@echo "  make install - загрузить модуль (insmod)"
	@echo "  make remove  - выгрузить модуль (rmmod)"
	@echo "  make reload  - перезагрузить модуль"
	@echo ""
	@echo "после загрузки читайте: cat /proc/driverhelper"
