# Фургон и обочина · 0.7.0-dev

Возьмите бензиновую канистру в руки, исправный шланг во вторую руку или на пояс. Для 20 л нужен пояс. У левого лючка брошенного фургона нажмите ЛКМ или RT. На экипаж доступно 5 л. Остаток сохраняется. Если отойти или убрать шланг до конца действия, расхода не будет. Для перелива из канистры в машину удерживайте E.

## Blender

После клонирования для редактирования моделей обочины можно заново создать исходные сцены. Генератор пропускает существующие файлы. Ручные правки сохраняйте в отдельной резервной копии. У [универсала](wagon_07_ru.md) свой генератор.

```powershell
& 'C:\Program Files\Blender Foundation\Blender 5.1\blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/create_roadside.py
```

В локальной папке `art/blender/roadside` лежат столб `pole.blend`, сосна `pine.blend`, куст `bush.blend` и сухой куст `scrub.blend`. Сохраняйте основание в начале координат, масштаб в метрах и точки крепления `Wire_L`, `Wire_R` на столбе. Экспорт объединяет видимые меши и запекает однотонные Base Color в цвета вершин. Для экспорта всех моделей уберите `-- pole`.

```powershell
& 'C:\Program Files\Blender Foundation\Blender 5.1\blender.exe' --background --factory-startup --disable-autoexec --python-exit-code 1 --python tools/export_roadside.py -- pole
```

Сцены Blender исключены из Git. Игровые `assets/roadside/*.glb` идут через Git LFS. Файлы `.import` остаются в Git. Перед первым импортом выполните `git lfs pull`. Проверки в Godot — `siphon_07`, `lay_bys_07`, `roadside_models_07`.
