[English](README.md) | [Русский](README.ru.md) | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Français](README.fr.md) | **العربية** | [Italiano](README.it.md) | [Deutsch](README.de.md)

<div dir="rtl">

# turbo-macos

سكربتان يجعلان آلة macOS الافتراضية (VMware + OpenCore، مثل [OC4VM](https://github.com/DrDonk/OC4VM)) أو جهاز هاكنتوش يعمل بـ OpenCore دون تسريع رسومي (GPU) أسرع وأخف ما يمكن. يُضحّى بالمظهر من أجل السرعة.

- **`mac-turbo.sh`** يعمل داخل macOS. ينشئ نسخة احتياطية، ثم يعطّل SIP عبر OpenCore ويعيد التشغيل، ثم يحسّن النظام بعد تسجيل دخولك، ويزيل نفسه من التشغيل التلقائي ويعيد التشغيل مرة أخرى.
- **`vm-turbo.ps1`** يعمل على المضيف بنظام Windows. يضبط ملف ‎`.vmx`‎ الخاص بالآلة الافتراضية والمضيف نفسه وفق المعالج والذاكرة المتوفرين فعلًا في هذا المضيف.

## لماذا

لا يحصل macOS داخل VMware على تسريع Metal، لذلك يرسم WindowServer كل شيء برمجيًا على المعالج. تصبح Liquid Glass والشفافية والتمويه والحركات مكلفة، وكذلك عشرات خدمات الخلفية التي يشغّلها macOS من تلقاء نفسه: Siri وApple Intelligence وتحليل الصور والوسائط وiCloud والقياس عن بُعد وفهرسة Spotlight.

قياسات على آلة افتراضية واحدة (macOS 26.7.2 في VMware Workstation، ‏4 vCPU، ‏8 GB RAM، مضيف Ryzen 7 5700U):

| | قبل | بعد |
|---|---|---|
| load average بعد دقائق من الإقلاع | 348 | 0.4 |
| العمليات الجارية | ~500 | ~300 |
| الذاكرة الحرة | 355 MB | 4.2 GB |

## تحذيرات

- **سيتم تعطيل SIP.** من دون System Integrity Protection يستطيع البرنامج الخبيث الذي يحصل على صلاحيات root تعديل ملفات النظام والاختباء بشكل أفضل بكثير. ستصل تحديثات macOS كمثبّتات كاملة (~15 GB) بدلًا من تحديثات صغيرة، وقد ترفض بعض التطبيقات العمل (Apple Pay وبعض تطبيقات iOS).
- **يضيف `vm-turbo.ps1` استثناءات إلى Windows Defender** لمجلد الآلة الافتراضية و‎`vmware-vmx.exe`‎. لن يفحص Defender الملفات الموجودة هناك.
- **ستتوقف ميزات كثيرة عن العمل** (انظر [ما الذي يتوقف عن العمل](#ما-الذي-يتوقف-عن-العمل)).
- قد يؤدي تعديل خاطئ لملف ‎`config.plist`‎ في OpenCore إلى منع الآلة الافتراضية من الإقلاع. **التقط لقطة (snapshot) للآلة الافتراضية أولًا.**
- يحتفظ كلا السكربتين بنسخة مما يغيّرانه ويستطيعان استعادته، لكن هذا إعداد غير مدعوم. استخدمه على مسؤوليتك.

## بدء سريع

1. التقط لقطة للآلة الافتراضية في VMware.
2. أطفئ macOS. على مضيف Windows افتح PowerShell **كمسؤول**:

</div>

```powershell
Invoke-WebRequest https://raw.githubusercontent.com/insigmo/turbo-macos/master/vm-turbo.ps1 -OutFile vm-turbo.ps1
powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1 -DryRun
powershell -ExecutionPolicy Bypass -File .\vm-turbo.ps1
```

<div dir="rtl">

3. شغّل الآلة الافتراضية. في macOS افتح Terminal:

</div>

```bash
curl -fsSL https://raw.githubusercontent.com/insigmo/turbo-macos/master/mac-turbo.sh -o mac-turbo.sh
sudo bash mac-turbo.sh
```

<div dir="rtl">

4. سيعيد الماك التشغيل. سجّل الدخول مجددًا وانتظر: سيظهر إشعار بأن التحسين جارٍ، وعند الانتهاء يعيد الماك التشغيل مرة أخرى.

## mac-turbo.sh

</div>

```bash
sudo bash mac-turbo.sh            # start: backup, SIP off, reboot, optimize, reboot
bash mac-turbo.sh status          # show what the script sees; changes nothing
sudo bash mac-turbo.sh restore    # restore everything from the backup (SIP too) and reboot
```

<div dir="rtl">

- `start` (الافتراضي): نسخة احتياطية، تعطيل SIP، إعادة تشغيل، تحسين، إعادة تشغيل.
- `status`: يعرض ما يراه السكربت ولا يغيّر شيئًا.
- `restore`: يستعيد كل شيء من النسخة الاحتياطية (بما في ذلك SIP) ثم يعيد التشغيل.

### كيف يعمل

1. **نسخة احتياطية** في ‎`~/speedup-backup`‎: تفضيلات المستخدم، قائمة الخدمات المعطّلة، إعدادات الطاقة، حالة Spotlight، مخزن الخلفيات، تفضيلات Software Update وتقارير الأعطال، نسخة من ‎`config.plist`‎ في OpenCore والقيمة الأصلية لـ ‎`csr-active-config`‎. لا تُستبدل النسخة الاحتياطية الموجودة أبدًا، لذا تحتفظ النسخة الأولى دائمًا بالحالة الأصلية.
2. **تعطيل SIP.** يعثر السكربت على ‎`EFI/OC/config.plist`‎ (ويركّب أقسام EFI عند الحاجة)، ويضبط ‎`csr-active-config`‎ على ‎`FF0F0000`‎ ويضيف المفتاح إلى ‎`NVRAM > Delete`‎ كي يكتبه OpenCore عند الإقلاع. ثم يثبّت LaunchDaemon ويعيد التشغيل.
3. **بعد إعادة التشغيل** ينتظر الـ daemon حتى تسجّل الدخول، لأن نصف الإعدادات موجود في جلسة المستخدم، ثم يبدأ التحسين.
4. **التنظيف.** يحذف الـ LaunchDaemon ويعيد التشغيل للمرة الأخيرة.

إذا كان SIP معطّلًا مسبقًا، يحسّن السكربت فورًا ويعيد التشغيل مرة واحدة. وإذا لم يجد إعدادات OpenCore (جهاز Mac حقيقي)، يتوقف ويطلب منك تشغيل ‎`csrutil disable`‎ من وضع Recovery.

سجل التقدم: ‎`/var/log/mac-turbo.log`‎.

### ما الذي يغيّره

| المجال | التغيير |
|---|---|
| المظهر | تفعيل تقليل الشفافية وتقليل الحركة، تعطيل Liquid Glass (‎`com.apple.SwiftUI.DisableSolarium`‎)، تعطيل حركات النوافذ والتمرير وQuick Look وDock وFinder |
| سطح المكتب | خلفية سوداء ثابتة، وكذلك لشاشة الخمول (بلا فيديو جوي)، بلا أيقونات على سطح المكتب، تعطيل Stage Manager والأدوات المصغّرة |
| خدمات المستخدم | تعطيل وإلغاء تحميل 125 من launch agents: ‏Siri وApple Intelligence وتحليل الصور والوسائط وiCloud و«تحديد الموقع» والرسائل وFaceTime وGame Center ومدة استخدام الجهاز وHomeKit والاقتراحات والتحليلات وواجهة Spotlight |
| خدمات النظام | 24 daemon: تقارير الأعطال، التحليلات، spindump، ‏tailspin، سجل الطاقة، «تحديد الموقع»، Game Controller، مدير النماذج، خدمات Neural Engine وTouch ID |
| Spotlight | تعطيل الفهرسة على كل الأقراص ومسح الفهرس |
| الطاقة | بلا سكون أو standby أو Power Nap أو إيقاظ عبر الشبكة، وحذف صورة السكون |
| التحديثات | تحديثات الأمان تستمر في التثبيت، ولم تعد تحديثات macOS الكبيرة تُنزَّل مسبقًا في الخلفية |

وكيل تسجيل دخول (‎`~/Library/LaunchAgents/local.speedup.disable-agents.plist`‎) يعيد تطبيق قائمة خدمات المستخدم عند كل تسجيل دخول.

تُركت عمدًا دون تغيير: التقاط الشاشة وTCC والحافظة والصوت وإمكانية الوصول والشبكة (كي تستمر أدوات سطح المكتب البعيد في العمل)، وSafari وSoftware Update وقائمة تخطيط لوحة المفاتيح وFileVault.

### ما الذي يتوقف عن العمل

Siri وApple Intelligence، ‏iCloud و«تحديد الموقع»، الرسائل وFaceTime، ‏AirDrop وHandoff، مزامنة التقويم والتذكيرات، طلبات الموقع، تحويل النص إلى كلام، بحث Spotlight واختصار Cmd+Space (افتح التطبيقات من Finder أو Dock)، والخلفيات المتحركة والجوية.

### الاستعادة

يقوم ‎`sudo bash mac-turbo.sh restore`‎ باستيراد التفضيلات المحفوظة، وإعادة تفعيل كل الخدمات التي كانت مفعّلة سابقًا، وإعادة تشغيل فهرسة Spotlight، وإرجاع إعدادات الطاقة إلى قيم macOS الافتراضية، واستعادة الخلفية وتفضيلات التحديث، وكتابة القيمة الأصلية لـ ‎`csr-active-config`‎ في OpenCore وNVRAM، وحذف التشغيل التلقائي ووكيل تسجيل الدخول، ثم إعادة التشغيل.

## vm-turbo.ps1

شغّله في PowerShell بصلاحيات المسؤول على مضيف Windows، والآلة الافتراضية مطفأة.

</div>

```powershell
.\vm-turbo.ps1 -DryRun            # show the plan; changes nothing, no admin needed
.\vm-turbo.ps1                    # apply (backs everything up first)
.\vm-turbo.ps1 -NoNvme            # apply, but keep the system disk on SATA
.\vm-turbo.ps1 -RemoveStaleVmem   # also delete leftover *.vmem memory files in the VM folder
.\vm-turbo.ps1 -Restore           # put back the .vmx, VMware config.ini, Defender and power plan
.\vm-turbo.ps1 -VmxPath C:\VMs\macos\macos.vmx   # pick the VM explicitly
```

<div dir="rtl">

- ‏`-DryRun`: يعرض الخطة دون أي تغيير، ولا يحتاج صلاحيات المسؤول.
- بلا خيارات: يطبّق التغييرات بعد أخذ نسخة احتياطية.
- ‏`-NoNvme`: يطبّق التغييرات لكن يُبقي قرص النظام على SATA.
- ‏`-RemoveStaleVmem`: يحذف أيضًا ملفات الذاكرة ‎`*.vmem`‎ المتبقية في مجلد الآلة الافتراضية.
- ‏`-Restore`: يعيد ‎`.vmx`‎ و‎`config.ini`‎ الخاص بـ VMware وDefender وخطة الطاقة.
- ‏`-VmxPath`: يحدد الآلة الافتراضية صراحةً.

من دون ‎`-VmxPath`‎ يأخذ السكربت أول آلة افتراضية نظامها الضيف ‎`darwin`‎ من قائمة الآلات الحديثة في VMware Workstation.

| أين | التغيير |
|---|---|
| المعالج | عدد vCPU = الأنوية الفعلية − 2 (من 2 إلى 8)، كلها في مقبس واحد |
| الذاكرة | لا تُخفَّض أبدًا؛ تُرفع إلى نصف ذاكرة المضيف إن كان ذلك أكبر، دون تجاوز ذاكرة المضيف − 4 GB أو 16 GB |
| ملف الذاكرة | ‎`mainMem.useNamedFile = FALSE`‎: لم تعد ذاكرة الآلة الافتراضية تُنسخ إلى ملف ‎`.vmem`‎ على القرص |
| عبء الذاكرة | ‎`MemTrimRate = 0`‎، ‎`sched.mem.pshare.enable = FALSE`‎ |
| القرص | نقل قرص النظام من SATA إلى NVMe (يمكن تخطيه بـ ‎`-NoNvme`‎) |
| Defender | استثناء مجلد الآلة الافتراضية و‎`vmware-vmx.exe`‎ من الفحص |
| الطاقة | خطة الطاقة «أداء عالٍ» |
| VMware | ‎`prefvmx.minVmMemPct = 100`‎ في ‎`config.ini`‎: تبقى ذاكرة الآلة الافتراضية في ذاكرة المضيف |

لا يُمسّ: بطاقة الشبكة (يستخدم OC4VM ‏‎`e1000e`‎ عمدًا)، والصوت، وإعدادات 3D. فرض تسريع 3D لا يمنح macOS ‏Metal وقد يتسبب في انهيار VMware.

تُحفظ النسخة الاحتياطية في ‎`vm-turbo-backup\`‎ بجوار ملف ‎`.vmx`‎. إذا لم يقلع macOS بعد نقل القرص، شغّل ‎`.\vm-turbo.ps1 -Restore`‎.

يُبقي ‎`prefvmx.minVmMemPct = 100`‎ كل ذاكرة الآلة الافتراضية في الذاكرة الفعلية، لذا قد يرفض VMware تشغيل آلة افتراضية ثانية في الوقت نفسه على مضيف ذي ذاكرة قليلة.

## قيود معروفة

- **قد يتسبب التقاط الشاشة في انهيار WindowServer.** مع العرض البرمجي، إذا طلب تطبيق من ScreenCaptureKit مخرجات 10-bit أو YUV ينهار WindowServer (‎`The software renderer does not support 10-bit or YUV DisplayStream output`‎). عندها يعيد macOS تشغيل الجلسة ويومض سطح المكتب باللون الأبيض. الإصلاح مكانه التطبيق الذي يلتقط الشاشة: طلب BGRA بعمق 8-bit (‎`kCVPixelFormatType_32BGRA`‎).
- ما زال WallpaperAgent يحمّل امتداد الخلفيات الجوية (نحو 14 MB). إزالته تتطلب تعديل قرص النظام المختوم.
- تبقى الخدمات المعطّلة معطّلة بعد إعادة التشغيل فقط ما دام SIP معطّلًا.
- قوائم الخدمات مضبوطة لـ macOS 26 Tahoe على x86_64. في الإصدارات الأخرى قد لا توجد بعض المعرّفات، فيتم تخطيها.

## تم الاختبار على

macOS 26.7.2 (Tahoe)، ‏VMware Workstation على Windows 11، ‏OC4VM 3.0.1، مضيف AMD Ryzen 7 5700U، ‏16 GB RAM.

## الترخيص

[GPL-3.0](LICENSE)

</div>
