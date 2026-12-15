import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../models/parametres.dart';
import '../../providers.dart';
import '../atelier/atelier_screen.dart';
import '../securite/utilisateurs_screen.dart';
import 'champs_mesure_screen.dart';
import 'sauvegarde_screen.dart';

class ParametresScreen extends ConsumerWidget {
  const ParametresScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final parametres = ref.watch(parametresProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Paramètres')),
      body: parametres.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Erreur : $e')),
        data: (p) => _Formulaire(initial: p),
      ),
    );
  }
}

class _Formulaire extends ConsumerStatefulWidget {
  const _Formulaire({required this.initial});

  final Parametres initial;

  @override
  ConsumerState<_Formulaire> createState() => _FormulaireState();
}

class _FormulaireState extends ConsumerState<_Formulaire> {
  late final _nom = TextEditingController(text: widget.initial.nomAtelier);
  late final _tel = TextEditingController(text: widget.initial.telephone);
  late final _delai = TextEditingController(text: '${widget.initial.delaiDefaut}');
  late final _parPiece = TextEditingController(text: '${widget.initial.joursParPieceSupp}');
  late final _capacite = TextEditingController(text: '${widget.initial.capaciteJour}');
  late final Set<int> _jours = {...widget.initial.joursTravailles};
  late final Set<DateTime> _feries = {...widget.initial.joursFeries};
  late bool _notifActives = widget.initial.notifActives;
  late int _notifHeure = widget.initial.notifHeure;
  late int _notifRdv = widget.initial.notifRdvMinutes;
  late Future<bool?> _autorisees = ref.read(notificateurProvider).autorisees();
  bool _enCours = false;

  static const _delaisRdv = {
    0: 'Pas de rappel',
    30: '30 minutes avant',
    60: '1 heure avant',
    120: '2 heures avant',
    24 * 60: 'La veille, même heure',
  };

  static const _nomsJours = ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'];

  @override
  void dispose() {
    for (final c in [_nom, _tel, _delai, _parPiece, _capacite]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _enregistrer() async {
    if (_jours.isEmpty) {
      _message('Cochez au moins un jour de travail.');
      return;
    }
    setState(() => _enCours = true);
    await ref
        .read(parametresRepositoryProvider)
        .enregistrer(
          widget.initial.copyWith(
            nomAtelier: _nom.text.trim().isEmpty ? 'Mon atelier' : _nom.text.trim(),
            telephone: _tel.text.trim(),
            joursTravailles: _jours,
            joursFeries: _feries,
            delaiDefaut: int.tryParse(_delai.text) ?? widget.initial.delaiDefaut,
            joursParPieceSupp: int.tryParse(_parPiece.text) ?? widget.initial.joursParPieceSupp,
            capaciteJour: int.tryParse(_capacite.text) ?? widget.initial.capaciteJour,
            notifActives: _notifActives,
            notifHeure: _notifHeure,
            notifRdvMinutes: _notifRdv,
          ),
        );
    if (!mounted) return;
    setState(() => _enCours = false);
    rafraichirParametres(ref);
    _message('Paramètres enregistrés');
  }

  void _message(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));

  Future<void> _ajouterFerie() async {
    final d = await showDatePicker(
      context: context,
      firstDate: DateTime(DateTime.now().year - 1),
      lastDate: DateTime(DateTime.now().year + 3),
      helpText: 'Jour férié ou de fermeture',
    );
    if (d != null) setState(() => _feries.add(jour(d)));
  }

  Future<void> _ajouterPeriode() async {
    final periode = await showDialog<PeriodeForteDemande>(
      context: context,
      builder: (_) => const _PeriodeDialog(),
    );
    if (periode == null) return;
    await ref.read(parametresRepositoryProvider).ajouterPeriode(periode);
    rafraichirParametres(ref);
  }

  Future<void> _choisirHeure() async {
    final h = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _notifHeure ~/ 60, minute: _notifHeure % 60),
      helpText: 'Heure du récapitulatif',
    );
    if (h != null) setState(() => _notifHeure = h.hour * 60 + h.minute);
  }

  Future<void> _activerNotifications(bool oui) async {
    setState(() => _notifActives = oui);
    if (!oui) return;
    final notificateur = ref.read(notificateurProvider);
    await notificateur.demanderAutorisation();
    _relireAutorisation();
  }

  Future<void> _tester() async {
    final notificateur = ref.read(notificateurProvider);
    if (await notificateur.autorisees() == false && !await notificateur.demanderAutorisation()) {
      _relireAutorisation();
      return;
    }
    await notificateur.tester();
    _relireAutorisation();
  }

  /// Met à jour l'avertissement « Notifications bloquées ».
  void _relireAutorisation() {
    if (!mounted) return;
    final autorisees = ref.read(notificateurProvider).autorisees();
    setState(() {
      _autorisees = autorisees;
    });
  }

  List<Widget> _sectionNotifications(ThemeData theme) {
    final heure = formatHeure(DateTime(2000).add(Duration(minutes: _notifHeure)));
    return [
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Rappels sur le téléphone'),
        subtitle: const Text('Livraisons du jour, rendez-vous et commandes en retard'),
        value: _notifActives,
        onChanged: _activerNotifications,
      ),
      if (_notifActives) ...[
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.wb_sunny_outlined),
          title: const Text('Récapitulatif du matin'),
          subtitle: Text('Chaque jour à $heure, s\'il y a quelque chose à faire'),
          trailing: const Icon(Icons.edit_outlined),
          onTap: _choisirHeure,
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<int>(
          initialValue: _delaisRdv.containsKey(_notifRdv) ? _notifRdv : 60,
          isExpanded: true, // petit écran (360 points de large)
          decoration: const InputDecoration(
            labelText: 'Rappel des rendez-vous',
            helperText: 'Essayages et prises de mesures',
          ),
          items: [
            for (final e in _delaisRdv.entries)
              DropdownMenuItem(value: e.key, child: Text(e.value)),
          ],
          onChanged: (v) => setState(() => _notifRdv = v ?? 60),
        ),
        FutureBuilder<bool?>(
          future: _autorisees,
          builder: (context, s) => s.data == false
              ? Card(
                  margin: const EdgeInsets.only(top: 12),
                  color: theme.colorScheme.errorContainer,
                  child: const ListTile(
                    leading: Icon(Icons.notifications_off_outlined),
                    title: Text('Notifications bloquées'),
                    subtitle: Text(
                      'Autorisez-les dans les réglages du téléphone : '
                      'Applications › Tail Pro › Notifications.',
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _tester,
            icon: const Icon(Icons.notifications_active_outlined),
            label: const Text('Tester une notification'),
          ),
        ),
        Text(
          'Si les rappels n\'arrivent pas sur un Samsung : Paramètres du téléphone › '
          'Batterie › Limites d\'utilisation en arrière-plan, et vérifiez que Tail Pro '
          'n\'est pas « en veille ».',
          style: theme.textTheme.bodySmall,
        ),
      ],
    ];
  }

  Widget _nombre(TextEditingController c, String libelle, String suffixe, {String? aide}) =>
      TextField(
        controller: c,
        decoration: InputDecoration(labelText: libelle, suffixText: suffixe, helperText: aide),
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final periodes = ref.watch(periodesProvider);
    final feries = _feries.toList()..sort();
    Widget titre(String t) => Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 8),
      child: Text(t, style: theme.textTheme.titleMedium),
    );

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        titre('Atelier'),
        TextField(
          controller: _nom,
          decoration: const InputDecoration(labelText: 'Nom de l\'atelier'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _tel,
          decoration: const InputDecoration(labelText: 'Téléphone de l\'atelier'),
          keyboardType: TextInputType.phone,
        ),

        titre('Jours de travail'),
        Wrap(
          spacing: 8,
          children: [
            for (var i = 1; i <= 7; i++)
              FilterChip(
                label: Text(_nomsJours[i - 1]),
                selected: _jours.contains(i),
                onSelected: (oui) => setState(() => oui ? _jours.add(i) : _jours.remove(i)),
              ),
          ],
        ),

        titre('Calcul de la date de livraison'),
        Text(
          'Le délai est compté en jours de travail à partir de la date de prise de mesures.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        _nombre(_delai, 'Délai par défaut', 'jours', aide: 'Si le modèle n\'a pas de délai'),
        const SizedBox(height: 12),
        _nombre(_parPiece, 'Par pièce supplémentaire', 'jours'),
        const SizedBox(height: 12),
        _nombre(_capacite, 'Livraisons possibles par jour', 'max', aide: '0 : pas de limite'),

        titre('Jours fériés et fermetures'),
        if (feries.isEmpty) const Text('Aucun jour enregistré.'),
        for (final f in feries)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event_busy),
            title: Text(formatDate(f)),
            trailing: IconButton(
              tooltip: 'Retirer',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => setState(() => _feries.remove(f)),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _ajouterFerie,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter un jour'),
          ),
        ),

        titre('Notifications'),
        ..._sectionNotifications(theme),

        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: _enCours ? null : _enregistrer,
          icon: const Icon(Icons.check),
          label: const Text('Enregistrer les paramètres'),
        ),

        titre('Périodes de forte demande'),
        Text(
          'Jours ajoutés au délai pour les mesures prises pendant la période (Tabaski, fêtes…).',
          style: theme.textTheme.bodySmall,
        ),
        ...periodes.when(
          loading: () => [const LinearProgressIndicator()],
          error: (e, _) => [Text('Erreur : $e')],
          data: (liste) => [
            for (final p in liste)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.trending_up),
                title: Text('${p.libelle} · +${p.joursSupp} j'),
                subtitle: Text('Du ${formatDateCourte(p.debut)} au ${formatDateCourte(p.fin)}'),
                trailing: IconButton(
                  tooltip: 'Supprimer',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    await ref.read(parametresRepositoryProvider).supprimerPeriode(p.id!);
                    rafraichirParametres(ref);
                  },
                ),
              ),
          ],
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _ajouterPeriode,
            icon: const Icon(Icons.add),
            label: const Text('Ajouter une période'),
          ),
        ),

        titre('Sécurité'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Utilisateurs et code PIN'),
            subtitle: const Text('Verrouiller l\'appli, comptes des employés'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const UtilisateursScreen()),
            ),
          ),
        ),

        titre('En ligne'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('Atelier en ligne'),
            subtitle: const Text('Relier les téléphones de l\'atelier'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AtelierScreen()),
            ),
          ),
        ),

        titre('Données'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Sauvegarde et restauration'),
            subtitle: const Text('Garder une copie de tout hors du téléphone'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SauvegardeScreen()),
            ),
          ),
        ),

        titre('Mesures'),
        Card(
          child: ListTile(
            leading: const Icon(Icons.straighten),
            title: const Text('Champs de mesure'),
            subtitle: const Text('Ajouter, renommer ou masquer des mesures'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const ChampsMesureScreen()),
            ),
          ),
        ),
        const SizedBox(height: 32),
      ],
    );
  }
}

class _PeriodeDialog extends StatefulWidget {
  const _PeriodeDialog();

  @override
  State<_PeriodeDialog> createState() => _PeriodeDialogState();
}

class _PeriodeDialogState extends State<_PeriodeDialog> {
  final _libelle = TextEditingController();
  final _jours = TextEditingController(text: '3');
  DateTimeRange? _plage;

  @override
  void dispose() {
    _libelle.dispose();
    _jours.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valide =
        _libelle.text.trim().isNotEmpty && _plage != null && (int.tryParse(_jours.text) ?? 0) > 0;
    return AlertDialog(
      title: const Text('Période de forte demande'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _libelle,
            decoration: const InputDecoration(labelText: 'Nom (ex. Tabaski)'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.date_range),
            label: Text(
              _plage == null
                  ? 'Choisir les dates'
                  : '${formatDateCourte(_plage!.start)} → ${formatDateCourte(_plage!.end)}',
            ),
            onPressed: () async {
              final r = await showDateRangePicker(
                context: context,
                firstDate: DateTime(DateTime.now().year - 1),
                lastDate: DateTime(DateTime.now().year + 3),
              );
              if (r != null) setState(() => _plage = r);
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _jours,
            decoration: const InputDecoration(labelText: 'Jours ajoutés', suffixText: 'jours'),
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
        FilledButton(
          onPressed: valide
              ? () => Navigator.pop(
                  context,
                  PeriodeForteDemande(
                    libelle: _libelle.text.trim(),
                    debut: _plage!.start,
                    fin: _plage!.end,
                    joursSupp: int.parse(_jours.text),
                  ),
                )
              : null,
          child: const Text('Ajouter'),
        ),
      ],
    );
  }
}
