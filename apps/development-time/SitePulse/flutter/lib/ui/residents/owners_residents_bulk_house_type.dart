part of 'owners_residents_module_page.dart';

/// Opening the resident/flat import from the Daireler tab and assigning one
/// house type to several flats at once (#2261 UX7-10).
extension _BulkHouseTypeAndImport on _OwnersResidentsModulePageState {
  Future<void> _reloadAfterUnitsImport() async {
    final siteId = widget.controller.currentManagedSite?.id;
    await Future.wait([
      widget.controller.fetchBlocks(siteId: siteId),
      widget.controller.fetchHomeOwners(siteId: siteId),
      widget.controller.fetchDuesPeriods(),
      widget.controller.fetchSiteManagerOverview(
        siteId: siteId,
        period: widget.controller.selectedDuesMonth,
        includeAncillaryData: false,
      ),
    ]);
    if (mounted) _update(() {});
  }

  Future<void> _openUnitsImport() async {
    final imported = await AppFullscreenPage.push<bool>(
      context: context,
      builder: (_) => PersonImportPage(api: widget.personDirectoryGateway),
    );
    if (imported == true && mounted) await _reloadAfterUnitsImport();
  }

  Future<void> _openBulkHouseType() async {
    if (widget.controller.houseTypes.isEmpty) {
      SpToast.warning(
        context,
        'Önce Konut Tipleri & Tarifeler ekranından bir konut tipi tanımlayın.',
      );
      return;
    }
    final picked = await AppFullscreenPage.push<_BulkHouseTypeSelection>(
      context: context,
      builder: (_) => _BulkHouseTypePage(
        units: widget.controller.homeOwners,
        types: widget.controller.houseTypes,
      ),
    );
    if (picked == null || !mounted) return;
    var saved = 0;
    var failed = 0;
    for (final unitId in picked.unitIds) {
      final ok = await widget.controller.updateHomeOwner(
        unitId: unitId,
        houseType: picked.typeName,
      );
      if (ok) {
        saved++;
      } else {
        failed++;
      }
    }
    await widget.controller.fetchHomeOwners();
    if (!mounted) return;
    if (failed == 0) {
      SpToast.success(
        context,
        '$saved daireye ${picked.typeName} konut tipi atandı.',
      );
    } else {
      SpToast.warning(
        context,
        '$saved daireye konut tipi atandı, $failed daire kaydedilemedi.',
      );
    }
  }
}

class _BulkHouseTypeSelection {
  const _BulkHouseTypeSelection({
    required this.typeName,
    required this.unitIds,
  });

  final String typeName;
  final List<String> unitIds;
}

class _BulkHouseTypePage extends StatefulWidget {
  const _BulkHouseTypePage({required this.units, required this.types});

  final List<HomeOwnerItem> units;
  final List<HouseTypeTariff> types;

  @override
  State<_BulkHouseTypePage> createState() => _BulkHouseTypePageState();
}

class _BulkHouseTypePageState extends State<_BulkHouseTypePage> {
  String? _typeName;
  final Set<String> _selected = {};

  @override
  Widget build(BuildContext context) {
    final selectedUnits = _selected.length;
    return AppFullscreenPage(
      title: 'Toplu konut tipi ata',
      subtitle:
          '${widget.units.length} daire · ${widget.types.length} konut tipi',
      bottomBar: AppFullscreenPage.buildBottomBar(
        context: context,
        children: [
          testId(
            'bulk_house_type_save',
            FilledButton(
              key: const Key('bulk_house_type_save'),
              onPressed: _typeName == null || selectedUnits == 0
                  ? null
                  : () => Navigator.pop(
                      context,
                      _BulkHouseTypeSelection(
                        typeName: _typeName!,
                        unitIds: _selected.toList(),
                      ),
                    ),
              child: Text('Ata ($selectedUnits daire)'),
            ),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          testId(
            'bulk_house_type_type',
            DropdownButtonFormField<String>(
              key: const Key('bulk_house_type_type'),
              initialValue: _typeName,
              decoration: const InputDecoration(
                labelText: 'Konut tipi',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final type in widget.types)
                  DropdownMenuItem(
                    value: type.typeName,
                    child: Text(
                      '${type.typeName} · ${formatTry(type.duesAmount)}',
                    ),
                  ),
              ],
              onChanged: (value) => setState(() => _typeName = value),
            ),
          ),
          const SizedBox(height: AppSpacing.sm),
          Wrap(
            spacing: AppSpacing.sm,
            children: [
              testId(
                'bulk_house_type_select_all',
                TextButton(
                  key: const Key('bulk_house_type_select_all'),
                  onPressed: () => setState(() {
                    _selected.addAll(widget.units.map((u) => u.unitId));
                  }),
                  child: const Text('Tümünü seç'),
                ),
              ),
              testId(
                'bulk_house_type_clear',
                TextButton(
                  key: const Key('bulk_house_type_clear'),
                  onPressed: () => setState(_selected.clear),
                  child: const Text('Seçimi temizle'),
                ),
              ),
            ],
          ),
          for (final unit in widget.units)
            testId(
              'bulk_house_type_flat_${unit.unitId}',
              CheckboxListTile(
                key: Key('bulk_house_type_flat_${unit.unitId}'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _selected.contains(unit.unitId),
                onChanged: (checked) => setState(() {
                  if (checked == true) {
                    _selected.add(unit.unitId);
                  } else {
                    _selected.remove(unit.unitId);
                  }
                }),
                title: Text(unitLabel(unit.block, unit.unitNo)),
                subtitle: Text(
                  [
                    if (unit.houseType != null && unit.houseType!.isNotEmpty)
                      'Şu an: ${unit.houseType}',
                    if (unit.ownerFullName.trim().isNotEmpty)
                      unit.ownerFullName,
                  ].join(' · '),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
