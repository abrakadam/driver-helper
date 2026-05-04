/*
 * driverhelper_wdm.c - windows wdm driver для диагностики оборудования
 * совместимость: windows xp - windows 11 (x86/x64)
 * 
 * wdm (windows driver model) выбран для максимальной совместимости
 * работает на всех версиях windows от xp до 11
 */

#include <ntddk.h>
#include <wdf.h>
#include <initguid.h>
#include <pciioctl.h>
#include <acpiioct.h>

/* определение device interface guid */
DEFINE_GUID(GUID_DEVINTERFACE_DRIVERHELPER, 
    0x12345678, 0x1234, 0x1234, 0x12, 0x34, 0x56, 0x78, 0x9a, 0xbc, 0xde, 0xf0);

/* константы pci */
#define PCI_CONFIG_ADDRESS  0xCF8
#define PCI_CONFIG_DATA     0xCFC
#define PCI_ENABLE_BIT      0x80000000

/* структуры данных */
typedef struct _PCI_DEVICE_INFO {
    ULONG Bus;
    ULONG Device;
    ULONG Function;
    USHORT VendorID;
    USHORT DeviceID;
    UCHAR ClassCode;
    UCHAR SubClass;
    UCHAR ProgIF;
    CHAR ClassName[64];
} PCI_DEVICE_INFO, *PPCI_DEVICE_INFO;

typedef struct _CPU_INFO {
    CHAR Vendor[13];
    CHAR Brand[49];
    ULONG Family;
    ULONG Model;
    ULONG Stepping;
    ULONG64 TSCFrequency;
    BOOLEAN LongMode;
    BOOLEAN ACPI;
} CPU_INFO, *PCPU_INFO;

typedef struct _MEMORY_INFO {
    SIZE_T TotalPhysical;
    SIZE_T AvailablePhysical;
    SIZE_T TotalPageFile;
    SIZE_T AvailablePageFile;
    SIZE_T TotalVirtual;
    SIZE_T AvailableVirtual;
} MEMORY_INFO, *PMEMORY_INFO;

/* контекст устройства */
typedef struct _DEVICE_CONTEXT {
    WDFDEVICE Device;
    PCI_DEVICE_INFO PciDevices[256];
    ULONG PciDeviceCount;
    CPU_INFO CpuInfo;
    MEMORY_INFO MemoryInfo;
} DEVICE_CONTEXT, *PDEVICE_CONTEXT;

WDF_DECLARE_CONTEXT_TYPE_WITH_NAME(DEVICE_CONTEXT, GetDeviceContext)

/* прототипы функций */
DRIVER_INITIALIZE DriverEntry;
EVT_WDF_DRIVER_DEVICE_ADD DriverHelperEvtDeviceAdd;
EVT_WDF_IO_QUEUE_IO_DEVICE_CONTROL DriverHelperEvtIoDeviceControl;
EVT_WDF_IO_QUEUE_IO_READ DriverHelperEvtIoRead;

/* получение строки класса pci */
static VOID GetPciClassString(UCHAR ClassCode, PCHAR Buffer, SIZE_T Size)
{
    switch (ClassCode) {
        case 0x00: RtlStringCbCopyA(Buffer, Size, "prehistoric"); break;
        case 0x01: RtlStringCbCopyA(Buffer, Size, "storage"); break;
        case 0x02: RtlStringCbCopyA(Buffer, Size, "network"); break;
        case 0x03: RtlStringCbCopyA(Buffer, Size, "display"); break;
        case 0x04: RtlStringCbCopyA(Buffer, Size, "multimedia"); break;
        case 0x05: RtlStringCbCopyA(Buffer, Size, "memory"); break;
        case 0x06: RtlStringCbCopyA(Buffer, Size, "bridge"); break;
        case 0x07: RtlStringCbCopyA(Buffer, Size, "communication"); break;
        case 0x08: RtlStringCbCopyA(Buffer, Size, "system"); break;
        case 0x09: RtlStringCbCopyA(Buffer, Size, "input"); break;
        case 0x0A: RtlStringCbCopyA(Buffer, Size, "docking"); break;
        case 0x0B: RtlStringCbCopyA(Buffer, Size, "processor"); break;
        case 0x0C: RtlStringCbCopyA(Buffer, Size, "serial"); break;
        case 0x0D: RtlStringCbCopyA(Buffer, Size, "wireless"); break;
        case 0x0E: RtlStringCbCopyA(Buffer, Size, "intelligent"); break;
        case 0x0F: RtlStringCbCopyA(Buffer, Size, "satellite"); break;
        case 0x10: RtlStringCbCopyA(Buffer, Size, "encryption"); break;
        case 0x11: RtlStringCbCopyA(Buffer, Size, "signal"); break;
        default: RtlStringCbCopyA(Buffer, Size, "unknown"); break;
    }
}

/* чтение pci config space через порты (legacy метод для совместимости) */
static ULONG ReadPciConfigSpace(ULONG Bus, ULONG Device, ULONG Function, ULONG Offset)
{
    ULONG Address;
    ULONG Data = 0xFFFFFFFF;
    
    /* формирование адреса */
    Address = PCI_ENABLE_BIT | 
              ((Bus & 0xFF) << 16) | 
              ((Device & 0x1F) << 11) | 
              ((Function & 0x07) << 8) | 
              (Offset & 0xFC);
    
    /* запись адреса в config address port */
    __outdword(PCI_CONFIG_ADDRESS, Address);
    
    /* чтение данных из config data port */
    Data = __indword(PCI_CONFIG_DATA);
    
    return Data;
}

/* сканирование pci шины */
static VOID ScanPciBus(PDEVICE_CONTEXT Context)
{
    ULONG Bus, Device, Function;
    ULONG VendorDevice;
    ULONG ClassRevision;
    
    Context->PciDeviceCount = 0;
    
    for (Bus = 0; Bus < 256 && Context->PciDeviceCount < 256; Bus++) {
        for (Device = 0; Device < 32 && Context->PciDeviceCount < 256; Device++) {
            for (Function = 0; Function < 8 && Context->PciDeviceCount < 256; Function++) {
                /* чтение vendor/device id */
                VendorDevice = ReadPciConfigSpace(Bus, Device, Function, 0x00);
                
                /* проверка на существование устройства */
                if ((VendorDevice & 0xFFFF) == 0xFFFF) {
                    if (Function == 0) break; /* нет устройства, переход к следующему device */
                    continue; /* проверка next function */
                }
                
                /* чтение класса */
                ClassRevision = ReadPciConfigSpace(Bus, Device, Function, 0x08);
                
                /* заполнение информации */
                PPCI_DEVICE_INFO Info = &Context->PciDevices[Context->PciDeviceCount];
                Info->Bus = Bus;
                Info->Device = Device;
                Info->Function = Function;
                Info->VendorID = (USHORT)(VendorDevice & 0xFFFF);
                Info->DeviceID = (USHORT)(VendorDevice >> 16);
                Info->ClassCode = (UCHAR)((ClassRevision >> 24) & 0xFF);
                Info->SubClass = (UCHAR)((ClassRevision >> 16) & 0xFF);
                Info->ProgIF = (UCHAR)((ClassRevision >> 8) & 0xFF);
                
                GetPciClassString(Info->ClassCode, Info->ClassName, sizeof(Info->ClassName));
                
                Context->PciDeviceCount++;
                
                /* если function 0 не имеет multi-function bit, пропускаем остальные */
                if (Function == 0) {
                    ULONG HeaderType = ReadPciConfigSpace(Bus, Device, Function, 0x0C);
                    if (!(HeaderType & 0x00800000)) break;
                }
            }
        }
    }
}

/* получение информации о процессоре через cpuid */
static VOID GetCpuInfo(PCPU_INFO Info)
{
    int CpuInfoData[4] = {0};
    int MaxBasic;
    int MaxExtended;
    
    RtlZeroMemory(Info, sizeof(CPU_INFO));
    
    /* получение максимального уровня basic cpuid */
    __cpuid(CpuInfoData, 0);
    MaxBasic = CpuInfoData[0];
    
    /* vendor string */
    ((int*)Info->Vendor)[0] = CpuInfoData[1];
    ((int*)Info->Vendor)[1] = CpuInfoData[3];
    ((int*)Info->Vendor)[2] = CpuInfoData[2];
    Info->Vendor[12] = '\0';
    
    /* получение информации о процессоре (cpuid level 1) */
    if (MaxBasic >= 1) {
        __cpuid(CpuInfoData, 1);
        Info->Family = ((CpuInfoData[0] >> 8) & 0x0F) + ((CpuInfoData[0] >> 20) & 0xFF);
        Info->Model = ((CpuInfoData[0] >> 4) & 0x0F) | ((CpuInfoData[0] >> 12) & 0xF0);
        Info->Stepping = CpuInfoData[0] & 0x0F;
        Info->ACPI = (CpuInfoData[3] & (1 << 22)) != 0;
    }
    
    /* проверка long mode (cpuid extended 0x80000001) */
    __cpuid(CpuInfoData, 0x80000000);
    MaxExtended = CpuInfoData[0];
    
    if (MaxExtended >= 0x80000001) {
        __cpuid(CpuInfoData, 0x80000001);
        Info->LongMode = (CpuInfoData[3] & (1 << 29)) != 0;
    }
    
    /* brand string (cpuid extended 0x80000002-0x80000004) */
    if (MaxExtended >= 0x80000004) {
        __cpuid((int*)&Info->Brand[0], 0x80000002);
        __cpuid((int*)&Info->Brand[16], 0x80000003);
        __cpuid((int*)&Info->Brand[32], 0x80000004);
        Info->Brand[48] = '\0';
    }
    
    /* tsc frequency (примерная оценка) */
    Info->TSCFrequency = 0;
}

/* получение информации о памяти */
static VOID GetMemoryInfo(PMEMORY_INFO Info)
{
    SYSTEM_BASIC_INFORMATION BasicInfo;
    SYSTEM_PERFORMANCE_INFORMATION PerfInfo;
    NTSTATUS Status;
    
    RtlZeroMemory(Info, sizeof(MEMORY_INFO));
    
    /* используем zwquerySystemInformation для получения информации о памяти */
    Status = ZwQuerySystemInformation(SystemBasicInformation, 
                                      &BasicInfo, 
                                      sizeof(BasicInfo), 
                                      NULL);
    
    if (NT_SUCCESS(Status)) {
        Info->TotalPhysical = (SIZE_T)BasicInfo.NumberOfPhysicalPages * BasicInfo.PageSize;
    }
    
    Status = ZwQuerySystemInformation(SystemPerformanceInformation,
                                      &PerfInfo,
                                      sizeof(PerfInfo),
                                      NULL);
    
    if (NT_SUCCESS(Status)) {
        Info->AvailablePhysical = (SIZE_T)PerfInfo.AvailablePages * PAGE_SIZE;
    }
}

/* точка входа драйвера */
NTSTATUS DriverEntry(PDRIVER_OBJECT DriverObject, PUNICODE_STRING RegistryPath)
{
    WDF_DRIVER_CONFIG Config;
    NTSTATUS Status;
    
    UNREFERENCED_PARAMETER(RegistryPath);
    
    KdPrint(("driver helper: driver entry\n"));
    
    /* инициализация конфигурации драйвера */
    WDF_DRIVER_CONFIG_INIT(&Config, DriverHelperEvtDeviceAdd);
    
    /* создание framework driver */
    Status = WdfDriverCreate(DriverObject,
                             RegistryPath,
                             WDF_NO_OBJECT_ATTRIBUTES,
                             &Config,
                             WDF_NO_HANDLE);
    
    if (!NT_SUCCESS(Status)) {
        KdPrint(("driver helper: wdfDriverCreate failed 0x%08X\n", Status));
        return Status;
    }
    
    KdPrint(("driver helper: driver loaded successfully\n"));
    return STATUS_SUCCESS;
}

/* обработчик добавления устройства */
NTSTATUS DriverHelperEvtDeviceAdd(WDFDRIVER Driver, PWDFDEVICE_INIT DeviceInit)
{
    WDFDEVICE Device;
    PDEVICE_CONTEXT Context;
    WDF_IO_QUEUE_CONFIG QueueConfig;
    NTSTATUS Status;
    UNICODE_STRING DeviceName;
    UNICODE_STRING SymbolicLink;
    
    UNREFERENCED_PARAMETER(Driver);
    
    KdPrint(("driver helper: device add\n"));
    
    /* установка имени устройства */
    RtlInitUnicodeString(&DeviceName, L"\\Device\\DriverHelper");
    Status = WdfDeviceInitAssignName(DeviceInit, &DeviceName);
    if (!NT_SUCCESS(Status)) {
        return Status;
    }
    
    /* создание framework device */
    Status = WdfDeviceCreate(&DeviceInit,
                           WDF_NO_OBJECT_ATTRIBUTES,
                           &Device);
    if (!NT_SUCCESS(Status)) {
        KdPrint(("driver helper: wdfDeviceCreate failed 0x%08X\n", Status));
        return Status;
    }
    
    /* создание символической ссылки для доступа из user-mode */
    RtlInitUnicodeString(&SymbolicLink, L"\\DosDevices\\DriverHelper");
    Status = WdfDeviceCreateSymbolicLink(Device, &SymbolicLink);
    if (!NT_SUCCESS(Status)) {
        KdPrint(("driver helper: create symbolic link failed 0x%08X\n", Status));
        return Status;
    }
    
    /* инициализация контекста устройства */
    Context = GetDeviceContext(Device);
    Context->Device = Device;
    
    /* сбор информации о системе */
    ScanPciBus(Context);
    GetCpuInfo(&Context->CpuInfo);
    GetMemoryInfo(&Context->MemoryInfo);
    
    KdPrint(("driver helper: found %d pci devices\n", Context->PciDeviceCount));
    KdPrint(("driver helper: cpu: %s, brand: %s\n", Context->CpuInfo.Vendor, Context->CpuInfo.Brand));
    
    /* создание очереди для обработки запросов */
    WDF_IO_QUEUE_CONFIG_INIT_DEFAULT_QUEUE(&QueueConfig, WdfIoQueueDispatchSequential);
    QueueConfig.EvtIoDeviceControl = DriverHelperEvtIoDeviceControl;
    QueueConfig.EvtIoRead = DriverHelperEvtIoRead;
    
    Status = WdfIoQueueCreate(Device,
                              &QueueConfig,
                              WDF_NO_OBJECT_ATTRIBUTES,
                              WDF_NO_HANDLE);
    if (!NT_SUCCESS(Status)) {
        KdPrint(("driver helper: wdfIoQueueCreate failed 0x%08X\n", Status));
        return Status;
    }
    
    /* создание device interface */
    Status = WdfDeviceCreateDeviceInterface(Device, &GUID_DEVINTERFACE_DRIVERHELPER, NULL);
    if (!NT_SUCCESS(Status)) {
        KdPrint(("driver helper: create device interface failed 0x%08X\n", Status));
        return Status;
    }
    
    KdPrint(("driver helper: device created successfully\n"));
    return STATUS_SUCCESS;
}

/* ioctl коды */
#define IOCTL_DRIVERHELPER_GET_PCI_COUNT    CTL_CODE(FILE_DEVICE_UNKNOWN, 0x800, METHOD_BUFFERED, FILE_ANY_ACCESS)
#define IOCTL_DRIVERHELPER_GET_PCI_DEVICES  CTL_CODE(FILE_DEVICE_UNKNOWN, 0x801, METHOD_BUFFERED, FILE_ANY_ACCESS)
#define IOCTL_DRIVERHELPER_GET_CPU_INFO     CTL_CODE(FILE_DEVICE_UNKNOWN, 0x802, METHOD_BUFFERED, FILE_ANY_ACCESS)
#define IOCTL_DRIVERHELPER_GET_MEMORY_INFO   CTL_CODE(FILE_DEVICE_UNKNOWN, 0x803, METHOD_BUFFERED, FILE_ANY_ACCESS)

/* обработчик device control */
VOID DriverHelperEvtIoDeviceControl(WDFQUEUE Queue, WDFREQUEST Request,
                                    size_t OutputBufferLength, size_t InputBufferLength,
                                    ULONG IoControlCode)
{
    WDFDEVICE Device;
    PDEVICE_CONTEXT Context;
    NTSTATUS Status = STATUS_SUCCESS;
    PVOID OutputBuffer;
    size_t BytesReturned = 0;
    
    UNREFERENCED_PARAMETER(Queue);
    UNREFERENCED_PARAMETER(InputBufferLength);
    UNREFERENCED_PARAMETER(OutputBufferLength);
    
    Device = WdfIoQueueGetDevice(Queue);
    Context = GetDeviceContext(Device);
    
    switch (IoControlCode) {
        case IOCTL_DRIVERHELPER_GET_PCI_COUNT:
            Status = WdfRequestRetrieveOutputBuffer(Request, sizeof(ULONG), &OutputBuffer, NULL);
            if (NT_SUCCESS(Status)) {
                *(ULONG*)OutputBuffer = Context->PciDeviceCount;
                BytesReturned = sizeof(ULONG);
            }
            break;
            
        case IOCTL_DRIVERHELPER_GET_PCI_DEVICES:
            Status = WdfRequestRetrieveOutputBuffer(Request, 
                                                    sizeof(PCI_DEVICE_INFO) * Context->PciDeviceCount,
                                                    &OutputBuffer, NULL);
            if (NT_SUCCESS(Status)) {
                RtlCopyMemory(OutputBuffer, 
                             Context->PciDevices, 
                             sizeof(PCI_DEVICE_INFO) * Context->PciDeviceCount);
                BytesReturned = sizeof(PCI_DEVICE_INFO) * Context->PciDeviceCount;
            }
            break;
            
        case IOCTL_DRIVERHELPER_GET_CPU_INFO:
            Status = WdfRequestRetrieveOutputBuffer(Request, sizeof(CPU_INFO), &OutputBuffer, NULL);
            if (NT_SUCCESS(Status)) {
                RtlCopyMemory(OutputBuffer, &Context->CpuInfo, sizeof(CPU_INFO));
                BytesReturned = sizeof(CPU_INFO);
            }
            break;
            
        case IOCTL_DRIVERHELPER_GET_MEMORY_INFO:
            Status = WdfRequestRetrieveOutputBuffer(Request, sizeof(MEMORY_INFO), &OutputBuffer, NULL);
            if (NT_SUCCESS(Status)) {
                RtlCopyMemory(OutputBuffer, &Context->MemoryInfo, sizeof(MEMORY_INFO));
                BytesReturned = sizeof(MEMORY_INFO);
            }
            break;
            
        default:
            Status = STATUS_INVALID_DEVICE_REQUEST;
            break;
    }
    
    WdfRequestCompleteWithInformation(Request, Status, BytesReturned);
}

/* обработчик чтения - вывод отчёта в виде текста */
VOID DriverHelperEvtIoRead(WDFQUEUE Queue, WDFREQUEST Request, size_t Length)
{
    WDFDEVICE Device;
    PDEVICE_CONTEXT Context;
    NTSTATUS Status;
    PVOID Buffer;
    size_t BufferSize;
    CHAR Report[4096];
    size_t ReportLen;
    ULONG i;
    
    UNREFERENCED_PARAMETER(Queue);
    
    Device = WdfIoQueueGetDevice(Queue);
    Context = GetDeviceContext(Device);
    
    Status = WdfRequestRetrieveOutputBuffer(Request, 1, &Buffer, &BufferSize);
    if (!NT_SUCCESS(Status)) {
        WdfRequestComplete(Request, Status);
        return;
    }
    
    /* формирование отчёта */
    RtlZeroMemory(Report, sizeof(Report));
    
    ReportLen = 0;
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen, 
                                              sizeof(Report) - ReportLen,
                                              "=== driver helper windows report ===\r\n\r\n");
    
    /* cpu info */
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "=== cpu ===\r\n");
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "vendor: %s\r\n", Context->CpuInfo.Vendor);
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "brand: %s\r\n", Context->CpuInfo.Brand);
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "family: %d, model: %d, stepping: %d\r\n",
                                            Context->CpuInfo.Family,
                                            Context->CpuInfo.Model,
                                            Context->CpuInfo.Stepping);
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "long mode (64-bit): %s\r\n",
                                            Context->CpuInfo.LongMode ? "yes" : "no");
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "acpi: %s\r\n\r\n",
                                            Context->CpuInfo.ACPI ? "yes" : "no");
    
    /* memory info */
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "=== memory ===\r\n");
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "total physical: %llu mb\r\n",
                                            Context->MemoryInfo.TotalPhysical / (1024 * 1024));
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "available physical: %llu mb\r\n\r\n",
                                            Context->MemoryInfo.AvailablePhysical / (1024 * 1024));
    
    /* pci devices */
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "=== pci devices (%d found) ===\r\n",
                                            Context->PciDeviceCount);
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "bus:dev:fn vid:did class\r\n");
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "--------------------------\r\n");
    
    for (i = 0; i < Context->PciDeviceCount && i < 20; i++) {
        ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                                sizeof(Report) - ReportLen,
                                                "%02x:%02x.%x 0x%04x:0x%04x %s\r\n",
                                                Context->PciDevices[i].Bus,
                                                Context->PciDevices[i].Device,
                                                Context->PciDevices[i].Function,
                                                Context->PciDevices[i].VendorID,
                                                Context->PciDevices[i].DeviceID,
                                                Context->PciDevices[i].ClassName);
    }
    
    if (Context->PciDeviceCount > 20) {
        ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                                sizeof(Report) - ReportLen,
                                                "... (%d more devices)\r\n",
                                                Context->PciDeviceCount - 20);
    }
    
    ReportLen += (size_t)RtlStringCbPrintfA(Report + ReportLen,
                                            sizeof(Report) - ReportLen,
                                            "\r\n=== report end ===\r\n");
    
    /* копирование в буфер запроса */
    if (Length < ReportLen) {
        ReportLen = Length;
    }
    
    RtlCopyMemory(Buffer, Report, ReportLen);
    
    WdfRequestCompleteWithInformation(Request, STATUS_SUCCESS, ReportLen);
}
