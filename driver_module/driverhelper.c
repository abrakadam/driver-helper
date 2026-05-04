/*
 * driverhelper.c - linux kernel module для диагностики оборудования
 * полнофункциональный драйвер с выводом в /proc/driverhelper
 */

#include <linux/module.h>
#include <linux/kernel.h>
#include <linux/init.h>
#include <linux/pci.h>
#include <linux/acpi.h>
#include <linux/proc_fs.h>
#include <linux/seq_file.h>
#include <linux/smp.h>
#include <linux/cpufreq.h>
#include <linux/mm.h>
#include <linux/hwmon.h>
#include <linux/thermal.h>
#include <asm/processor.h>
#include <asm/cpufeature.h>

MODULE_LICENSE("GPL");
MODULE_AUTHOR("driver helper project");
MODULE_DESCRIPTION("hardware diagnostic driver - pci/acpi/cpu/memory/fan tester");
MODULE_VERSION("2.0");

static struct proc_dir_entry *driverhelper_entry;

/* === диагностика pci === */
static void scan_pci_devices(struct seq_file *m)
{
    struct pci_dev *pdev = NULL;
    int count = 0;

    seq_printf(m, "=== pci устройства ===\n");
    seq_printf(m, "%-4s %-3s %-3s %-6s %-6s %-20s\n",
               "bus", "dev", "fn", "vendor", "device", "class");
    seq_printf(m, "-----------------------------------------------------\n");

    for_each_pci_dev(pdev) {
        seq_printf(m, "%04x %02x  %02x  0x%04x 0x%04x %-20s\n",
                   pdev->bus->number,
                   PCI_SLOT(pdev->devfn),
                   PCI_FUNC(pdev->devfn),
                   pdev->vendor,
                   pdev->device,
                   pci_class_name(pdev->class >> 8));
        count++;

        if (count > 50) {  /* ограничение вывода */
            seq_printf(m, "... (и другие устройства)\n");
            break;
        }
    }
    seq_printf(m, "\nвсего устройств: %d\n\n", count);
}

/* === диагностика процессора === */
static void get_cpu_info(struct seq_file *m)
{
    struct cpuinfo_x86 *c;
    int i;

    seq_printf(m, "=== процессор (cpu) ===\n");

    for_each_online_cpu(i) {
        c = &cpu_data(i);

        seq_printf(m, "cpu %d:\n", i);
        seq_printf(m, "  vendor: %s\n", c->x86_vendor_id);
        seq_printf(m, "  model: %s\n", c->x86_model_id);
        seq_printf(m, "  семейство: %d\n", c->x86);
        seq_printf(m, "  модель: %d\n", c->x86_model);
        seq_printf(m, "  stepping: %d\n", c->x86_stepping);
        seq_printf(m, "  частота (tsc): %lu мгц\n",
                   (unsigned long)(c->tsc_khz / 1000));

        /* флаги cpu */
        seq_printf(m, "  поддержка long mode (64-bit): %s\n",
                   cpu_has(c, X86_FEATURE_LM) ? "да" : "нет");
        seq_printf(m, "  поддержка acpi: %s\n",
                   cpu_has(c, X86_FEATURE_ACPI) ? "да" : "нет");
        seq_printf(m, "  поддержка msr: %s\n",
                   cpu_has(c, X86_FEATURE_MSR) ? "да" : "нет");
        seq_printf(m, "  поддержка tsc: %s\n",
                   cpu_has(c, X86_FEATURE_TSC) ? "да" : "нет");
        seq_printf(m, "\n");
    }
}

/* === диагностика памяти === */
static void get_memory_info(struct seq_file *m)
{
    struct sysinfo si;

    seq_printf(m, "=== память (memory) ===\n");

    si_meminfo(&si);

    seq_printf(m, "всего ram: %lu мб\n",
               (si.totalram * PAGE_SIZE) / (1024 * 1024));
    seq_printf(m, "свободно: %lu мб\n",
               (si.freeram * PAGE_SIZE) / (1024 * 1024));
    seq_printf(m, "буферы: %lu мб\n",
               (si.bufferram * PAGE_SIZE) / (1024 * 1024));
    seq_printf(m, "размер страницы: %lu байт\n", PAGE_SIZE);
    seq_printf(m, "\n");
}

/* === диагностика acpi === */
static void get_acpi_info(struct seq_file *m)
{
    #ifdef CONFIG_ACPI
    struct acpi_table_fadt *fadt = NULL;
    acpi_status status;

    seq_printf(m, "=== acpi ===\n");

    status = acpi_get_table(ACPI_SIG_FADT, 0,
                            (struct acpi_table_header **)&fadt);

    if (ACPI_SUCCESS(status) && fadt) {
        seq_printf(m, "fadt (fixed acpi description table) найден:\n");
        seq_printf(m, "  oem: %.6s\n", fadt->header.oem_id);
        seq_printf(m, "  ревизия: %d\n", fadt->header.revision);

        /* адреса pm */
        seq_printf(m, "  pm1a_evt_blk: 0x%08x\n",
                   fadt->pm1a_event_block);
        seq_printf(m, "  pm1a_cnt_blk: 0x%08x\n",
                   fadt->pm1a_control_block);
        seq_printf(m, "  pm_tmr_blk: 0x%08x\n",
                   fadt->pm_timer_block);
        seq_printf(m, "  pm_gpe0_blk: 0x%08x\n",
                   fadt->gpe0_block);

        /* поддержка сна */
        seq_printf(m, "  поддержка s0 (работа): да\n");
        seq_printf(m, "  поддержка s1: %s\n",
                   (fadt->sleep_control & 0x01) ? "да" : "нет");
        seq_printf(m, "  поддержка s3 (suspend-to-ram): %s\n",
                   (fadt->sleep_control & 0x04) ? "да" : "нет");
        seq_printf(m, "  поддержка s4 (hibernate): %s\n",
                   (fadt->sleep_control & 0x08) ? "да" : "нет");
        seq_printf(m, "  поддержка s5 (soft-off): %s\n",
                   (fadt->sleep_control & 0x10) ? "да" : "нет");
    } else {
        seq_printf(m, "fadt не найден или acpi недоступен\n");
    }

    acpi_put_table((struct acpi_table_header *)fadt);
    #else
    seq_printf(m, "=== acpi ===\n");
    seq_printf(m, "acpi поддержка отключена в ядре\n");
    #endif

    seq_printf(m, "\n");
}

/* === диагностика батареи === */
static void get_battery_info(struct seq_file *m)
{
    #ifdef CONFIG_ACPI_BATTERY
    struct acpi_battery *battery = NULL;
    struct power_supply *psy;
    struct device *dev;
    union power_supply_propval val;
    int ret;

    seq_printf(m, "=== батарея (battery) ===\n");

    psy = power_supply_get_by_name("BAT0");
    if (!psy)
        psy = power_supply_get_by_name("BAT1");

    if (psy) {
        seq_printf(m, "батарея найдена: %s\n", psy->desc->name);

        ret = power_supply_get_property(psy, POWER_SUPPLY_PROP_STATUS, &val);
        if (!ret) {
            const char *status_str[] = {
                "unknown", "charging", "discharging", "not charging", "full"
            };
            if (val.intval >= 0 && val.intval <= 4)
                seq_printf(m, "  статус: %s\n", status_str[val.intval]);
        }

        ret = power_supply_get_property(psy, POWER_SUPPLY_PROP_CAPACITY, &val);
        if (!ret)
            seq_printf(m, "  заряд: %d%%\n", val.intval);

        ret = power_supply_get_property(psy, POWER_SUPPLY_PROP_VOLTAGE_NOW, &val);
        if (!ret)
            seq_printf(m, "  напряжение: %d мв\n", val.intval);

        ret = power_supply_get_property(psy, POWER_SUPPLY_PROP_TEMP, &val);
        if (!ret)
            seq_printf(m, "  температура: %d.%d град цельсия\n",
                       val.intval / 10, val.intval % 10);

        power_supply_put(psy);
    } else {
        seq_printf(m, "батарея не обнаружена (возможно настольный пк)\n");
    }
    #else
    seq_printf(m, "=== батарея (battery) ===\n");
    seq_printf(m, "поддержка батарей отключена в ядре\n");
    #endif

    seq_printf(m, "\n");
}

/* === диагностика температуры и вентиляторов === */
static void get_thermal_info(struct seq_file *m)
{
    #if defined(CONFIG_THERMAL) || defined(CONFIG_HWMON)
    struct thermal_zone_device *tz;
    int temp, ret;
    int zone_id = 0;

    seq_printf(m, "=== температура (thermal) ===\n");

    list_for_each_entry(tz, &thermal_tz_list, node) {
        ret = thermal_zone_get_temp(tz, &temp);
        if (!ret) {
            seq_printf(m, "зона %d (%s): %d.%03d град цельсия\n",
                       zone_id, tz->type,
                       temp / 1000, temp % 1000);
            zone_id++;
        }
    }

    if (zone_id == 0)
        seq_printf(m, "термальные зоны не обнаружены\n");

    seq_printf(m, "\n");

    /* вентиляторы */
    seq_printf(m, "=== вентиляция (fans) ===\n");
    seq_printf(m, "(доступно через hwmon интерфейс)\n");
    seq_printf(m, "путь: /sys/class/hwmon/hwmon*/\n");

    #else
    seq_printf(m, "=== температура и вентиляция ===\n");
    seq_printf(m, "thermal/hwmon поддержка отключена в ядре\n");
    #endif

    seq_printf(m, "\n");
}

/* === вывод полного отчёта === */
static void generate_full_report(struct seq_file *m)
{
    seq_printf(m, "=====================================================\n");
    seq_printf(m, "driver helper v2.0 - отчёт диагностики оборудования\n");
    seq_printf(m, "=====================================================\n\n");

    get_cpu_info(m);
    get_memory_info(m);
    scan_pci_devices(m);
    get_acpi_info(m);
    get_battery_info(m);
    get_thermal_info(m);

    seq_printf(m, "=====================================================\n");
    seq_printf(m, "отчёт завершён\n");
    seq_printf(m, "=====================================================\n");
}

/* === callbacks для /proc === */
static int driverhelper_show(struct seq_file *m, void *v)
{
    generate_full_report(m);
    return 0;
}

static int driverhelper_open(struct inode *inode, struct file *file)
{
    return single_open(file, driverhelper_show, NULL);
}

static const struct proc_ops driverhelper_fops = {
    .proc_open = driverhelper_open,
    .proc_read = seq_read,
    .proc_lseek = seq_lseek,
    .proc_release = single_release,
};

/* === инициализация модуля === */
static int __init driverhelper_init(void)
{
    printk(KERN_INFO "driver helper: loading module v2.0\n");

    /* создание /proc/driverhelper */
    driverhelper_entry = proc_create("driverhelper", 0444, NULL, &driverhelper_fops);
    if (!driverhelper_entry) {
        printk(KERN_ERR "driver helper: failed to create /proc/driverhelper\n");
        return -ENOMEM;
    }

    printk(KERN_INFO "driver helper: created /proc/driverhelper\n");
    printk(KERN_INFO "driver helper: читайте /proc/driverhelper для отчёта\n");

    return 0;
}

/* === выгрузка модуля === */
static void __exit driverhelper_exit(void)
{
    if (driverhelper_entry)
        proc_remove(driverhelper_entry);

    printk(KERN_INFO "driver helper: module unloaded\n");
}

module_init(driverhelper_init);
module_exit(driverhelper_exit);
