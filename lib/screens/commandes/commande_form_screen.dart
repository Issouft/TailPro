import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/format.dart';
import '../../models/client.dart';
import '../../models/commande.dart';
import '../../models/mesure.dart';
import '../../models/modele.dart';
import '../../models/paiement.dart';
import '../../providers.dart';
import '../../services/date_livraison.dart';
import '../../services/photos.dart';
import '../mesures/saisie_mesures_screen.dart';
import 'encaissement_dialog.dart';

/// Création ou modification d'une commande. Renvoie l'id enregistré.
///
/// La date de livraison est proposée à partir de la date de la prise de
/// mesures choisie ; le couturier peut toujours fixer sa propre date.
class CommandeFormScreen extends ConsumerStatefulWidget {
  const CommandeFormScreen({super.key, required this.client, this.commande});

  final Client client;
  final Commande? commande;

  @override
  ConsumerState<CommandeFormScreen> createState() => _CommandeFormScreenState();
}

class _CommandeFormScreenState extends ConsumerState<CommandeFormScreen> {
  late final Commande? _c = widget.commande;
  late final DateTime _dateCommande = _c?.dateCommande ?? DateTime.now();

  int? _priseId;
  bool _priseInitialisee = false;
  late final Set<int> _modeleIds = {...?_c?.modeleIds};
  late int _quantite = _c?.quantite ?? 1;
  /// Nouvelle commande : un tissu apporté par le client, à compléter ou retirer.
  late final List<_TissuSaisi> _tissus = [
    for (final t in _c?.tissus ?? const [Tissu()]) _TissuSaisi(t),
  ];
  late final List<String> _photosModele = [...?_c?.photosModele];

  /// Le modèle vient du catalogue ou d'une photo, pas des deux (null : pas encore choisi).
  late _SourceModele? _source = switch (_c) {
    final c? when c.modeleIds.isNotEmpty => _SourceModele.catalogue,
    final c? when c.photosModele.isNotEmpty => _SourceModele.photo,
    _ => null,
  };

  /// Photos prises pendant cette saisie : supprimées si la commande n'est pas enregistrée.
  final _photosAjoutees = <String>[];
  bool _enregistree = false;
  late final _prix = TextEditingController(text: _c == null ? '' : '${_c.prixTotal}');

  /// Avance d'une nouvelle commande ; ensuite, les paiements se gèrent sur la fiche.
  final _avance = TextEditingController();
  MoyenPaiement _moyenAvance = MoyenPaiement.especes;
  int get _verse => _c?.avance ?? lireMontant(_avance.text) ?? 0;

  late final _note = TextEditingController(text: _c?.note);

  /// Le prix suit les modèles choisis tant que le couturier ne l'a pas saisi.
  late bool _prixModifie = _c != null;

  /// Date fixée à la main (null : date conseillée).
  late DateTime? _dateManuelle = (_c?.dateRdvManuelle ?? false) ? _c!.dateRdv : null;

  Map<DateTime, int> _livraisons = const {};
  bool _enCours = false;

  @override
  void initState() {
    super.initState();
    if (_c != null) {
      _priseId = _c.priseId;
      _priseInitialisee = true;
    }
    ref
        .read(parametresRepositoryProvider)
        .livraisonsParJour(jour(DateTime.now()), saufCommandeId: _c?.id)
        .then((l) {
      if (mounted) setState(() => _livraisons = l);
    });
  }

  @override
  void dispose() {
    for (final c in [_prix, _avance, _note]) {
      c.dispose();
    }
    for (final t in _tissus) {
      t.description.dispose();
    }
    if (!_enregistree) {
      for (final p in _photosAjoutees) {
        Photos.supprimer(p);
      }
    }
    super.dispose();
  }

  void _majPrix(List<Modele> modeles) {
    if (_prixModifie) return;
    final total = modeles
        .where((m) => _modeleIds.contains(m.id))
        .fold<int>(0, (s, m) => s + (m.prixIndicatif ?? 0));
    _prix.text = total == 0 ? '' : '${total * _quantite}';
  }

  void _basculerModele(Modele m, List<Modele> modeles) => setState(() {
        _modeleIds.contains(m.id) ? _modeleIds.remove(m.id) : _modeleIds.add(m.id!);
        _majPrix(modeles);
      });

  /// Catalogue en plein écran, ouvert sur le modèle n° [depart].
  void _parcourir(List<Modele> modeles, int depart) => Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _ParcourirModeles(
            modeles: modeles,
            depart: depart,
            choisis: _modeleIds,
            onBasculer: (m) => _basculerModele(m, modeles),
          ),
        ),
      );

  /// Passe du catalogue à la photo (ou l'inverse) : ce qui avait été choisi
  /// de l'autre côté est retiré, après confirmation.
  Future<void> _changerSource(_SourceModele? source, List<Modele> modeles) async {
    if (source == null || source == _source) return;
    final aRetirer = source == _SourceModele.photo ? _modeleIds.isNotEmpty : _photosModele.isNotEmpty;
    if (aRetirer) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(source == _SourceModele.photo
              ? 'Retirer les modèles du catalogue ?'
              : 'Retirer les photos du modèle ?'),
          content: const Text('Une commande a soit un modèle du catalogue, soit une photo.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Retirer')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    setState(() {
      _source = source;
      if (source == _SourceModele.photo) {
        _modeleIds.clear();
      } else {
        _photosModele.clear();
      }
      _majPrix(modeles);
    });
  }

  Future<void> _nouvellePrise(PriseMesure? derniere) async {
    final id = await Navigator.push<int>(
      context,
      MaterialPageRoute(
        builder: (_) => SaisieMesuresScreen(client: widget.client, precedente: derniere),
      ),
    );
    if (id != null) setState(() => _priseId = id);
  }

  Future<void> _photoTissu(_TissuSaisi tissu) async {
    final chemin = await Photos.choisir(context);
    if (chemin != null && mounted) {
      setState(() {
        tissu.photo = chemin;
        _photosAjoutees.add(chemin);
      });
    }
  }

  void _retirerTissu(_TissuSaisi tissu) {
    setState(() => _tissus.remove(tissu));
    // Le champ texte est encore affiché jusqu'à la fin de cette image.
    WidgetsBinding.instance.addPostFrameCallback((_) => tissu.description.dispose());
  }

  Future<void> _choisirDate(DateTime actuelle) async {
    final aujourdhui = jour(DateTime.now());
    final debut = actuelle.isBefore(aujourdhui) ? actuelle : aujourdhui;
    final d = await showDatePicker(
      context: context,
      initialDate: actuelle,
      firstDate: debut,
      lastDate: aujourdhui.add(const Duration(days: 365)),
      helpText: 'Date de livraison',
    );
    if (d != null) setState(() => _dateManuelle = jour(d));
  }

  Future<void> _enregistrer(DateTime dateLivraison) async {
    final prix = lireMontant(_prix.text) ?? 0;
    if (prix > 0 && _verse > prix) {
      _message(_c == null
          ? 'L\'avance dépasse le prix total.'
          : 'Le client a déjà versé ${formatFcfa(_verse)}, plus que ce prix.');
      return;
    }
    setState(() => _enCours = true);
    final commande = Commande(
      id: _c?.id,
      clientId: widget.client.id!,
      priseId: _priseId,
      dateCommande: _dateCommande,
      tissus: [for (final t in _tissus) t.valeur],
      quantite: _quantite,
      prixTotal: prix,
      avance: _verse,
      statut: _c?.statut ?? StatutCommande.enCours,
      dateRdv: dateLivraison,
      dateRdvManuelle: _dateManuelle != null,
      note: _note.text.trim(),
      modeleIds: _modeleIds.toList(),
      photosModele: _photosModele,
    );
    final id = await ref.read(commandeRepositoryProvider).enregistrer(
          commande,
          moyen: _moyenAvance,
          encaissePar: ref.read(sessionProvider)?.nom ?? '',
        );
    _enregistree = true;
    // Photos retirées ou remplacées : fichiers supprimés.
    final gardees = commande.toutesLesPhotos.toSet();
    for (final p in [...?_c?.toutesLesPhotos, ..._photosAjoutees]) {
      if (!gardees.contains(p)) Photos.supprimer(p);
    }
    if (!mounted) return;
    rafraichirCommandes(ref);
    Navigator.pop(context, id);
  }

  void _message(String texte) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(texte)));

  @override
  Widget build(BuildContext context) {
    final prises = ref.watch(historiqueMesuresProvider(widget.client.id!));
    final actifs = ref.watch(modelesProvider(false));
    final archives = ref.watch(modelesProvider(true));
    final calcul = ref.watch(calculDateProvider);

    if (!_priseInitialisee && prises.hasValue) {
      _priseId = prises.value!.firstOrNull?.id;
      _priseInitialisee = true;
    }

    final listePrises = prises.value ?? const <PriseMesure>[];
    final prise = listePrises.where((p) => p.id == _priseId).firstOrNull;
    // Modèles proposés : les actifs, plus les archivés déjà dans la commande.
    final modeles = [
      ...?actifs.value,
      ...?archives.value?.where((m) => _modeleIds.contains(m.id)),
    ];
    final choisis = modeles.where((m) => _modeleIds.contains(m.id)).toList();

    final PropositionDate? proposition = calcul.value?.proposer(
      dateDepart: prise?.date ?? _dateCommande,
      delaisModeles: choisis.map((m) => m.delaiJours).toList(),
      quantite: _quantite,
      livraisonsPrevues: _livraisons,
      auPlusTot: _dateCommande,
    );
    final dateLivraison = _dateManuelle ?? proposition?.date;
    final avertissements = (_dateManuelle != null && calcul.hasValue)
        ? calcul.value!.avertissementsDateManuelle(
            _dateManuelle!,
            dateCalculee: proposition?.date,
            livraisonsPrevues: _livraisons,
          )
        : const <String>[];

    final theme = Theme.of(context);
    final voirFinances = ref.watch(peutVoirFinancesProvider);
    final peutEncaisser = ref.watch(peutEncaisserProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(_c == null ? 'Nouvelle commande' : 'Modifier la commande'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AvatarClient(initiales: widget.client.initiales, photo: widget.client.photo),
            title: Text(widget.client.nomComplet, style: theme.textTheme.titleMedium),
            subtitle: Text('Commande du ${formatDateCourte(_dateCommande)}'),
          ),
          const Divider(),

          // ------------------------------------------------ Mesures
          _Titre('Mesures'),
          if (prises.isLoading)
            const LinearProgressIndicator()
          else if (listePrises.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('Ce client n\'a pas encore de mesures. Le délai partira '
                        'de la date de la commande.'),
                    const SizedBox(height: 8),
                    FilledButton.tonalIcon(
                      onPressed: () => _nouvellePrise(null),
                      icon: const Icon(Icons.straighten),
                      label: const Text('Prendre les mesures'),
                    ),
                  ],
                ),
              ),
            )
          else ...[
            DropdownButtonFormField<int?>(
              initialValue: _priseId,
              key: ValueKey(_priseId),
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Prise de mesures utilisée'),
              items: [
                for (final p in listePrises)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text(
                      'Mesures du ${formatDateCourte(p.date)} · '
                      '${libellesGabarit[p.gabarit] ?? p.gabarit}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                const DropdownMenuItem(value: null, child: Text('Aucune')),
              ],
              onChanged: (v) => setState(() => _priseId = v),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _nouvellePrise(listePrises.first),
                icon: const Icon(Icons.add),
                label: const Text('Nouvelle prise de mesures'),
              ),
            ),
          ],

          // ------------------------------------------------ Modèles
          _Titre('Modèle'),
          SegmentedButton<_SourceModele>(
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(
                value: _SourceModele.catalogue,
                icon: Icon(Icons.checkroom),
                label: Text('Du catalogue'),
              ),
              ButtonSegment(
                value: _SourceModele.photo,
                icon: Icon(Icons.photo_camera),
                label: Text('En photo'),
              ),
            ],
            selected: {?_source},
            onSelectionChanged: (s) => _changerSource(s.firstOrNull, modeles),
          ),
          const SizedBox(height: 12),
          if (_source == null)
            Text('Choisissez un modèle du catalogue, ou prenez-le en photo.',
                style: theme.textTheme.bodySmall)
          else if (_source == _SourceModele.catalogue) ...[
            if (actifs.isLoading)
              const LinearProgressIndicator()
            else if (modeles.isEmpty)
              const Text('Le catalogue est vide : choisissez « En photo », ou ajoutez des '
                  'modèles dans l\'onglet Modèles.')
            else ...[
              Text(
                choisis.isEmpty
                    ? 'Touchez un modèle pour le choisir. Faites glisser pour voir les '
                        '${modeles.length} modèles ; appui long pour le voir en grand.'
                    : 'Choisi : ${choisis.map((m) => m.nom).join(', ')}',
                style: theme.textTheme.bodySmall,
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => _parcourir(modeles, 0),
                  icon: const Icon(Icons.fullscreen),
                  label: const Text('Parcourir en grand'),
                ),
              ),
              _CarrouselModeles(
                modeles: modeles,
                choisis: _modeleIds,
                onBasculer: (m) => _basculerModele(m, modeles),
                onVoir: (i) => _parcourir(modeles, i),
              ),
            ],
            // Commande déjà ajoutée au catalogue : ses photos d'origine restent jointes.
            if (_photosModele.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text('Photos jointes à la commande', style: theme.textTheme.bodySmall),
              const SizedBox(height: 6),
              ApercuPhotos(photos: _photosModele, taille: 72),
            ],
          ] else ...[
            Text(
              'Prenez le modèle en photo, ou choisissez une image dans la galerie '
              '(capture d\'écran…). Le délai par défaut de l\'atelier s\'applique.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            GaleriePhotos(
              photos: _photosModele,
              taille: 100,
              libelleAjout: 'Photo du modèle',
              onAjout: (p) => setState(() {
                _photosModele.add(p);
                _photosAjoutees.add(p);
              }),
              onRetrait: (p) => setState(() => _photosModele.remove(p)),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              const Text('Quantité'),
              const Spacer(),
              IconButton.outlined(
                tooltip: 'Moins',
                onPressed: _quantite > 1
                    ? () => setState(() {
                          _quantite--;
                          _majPrix(modeles);
                        })
                    : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 48,
                child: Text('$_quantite', textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
              ),
              IconButton.outlined(
                tooltip: 'Plus',
                onPressed: () => setState(() {
                  _quantite++;
                  _majPrix(modeles);
                }),
                icon: const Icon(Icons.add),
              ),
            ],
          ),

          // ------------------------------------------------ Tissu
          _Titre(_tissus.length > 1 ? 'Tissus (${_tissus.length})' : 'Tissu'),
          if (_tissus.isEmpty)
            Text('Aucun tissu précisé.', style: theme.textTheme.bodySmall),
          for (final (i, t) in _tissus.indexed)
            _CarteTissu(
              key: t.cle,
              numero: _tissus.length > 1 ? i + 1 : null,
              tissu: t,
              onSource: (s) => setState(() => t.source = s),
              onPhoto: () => _photoTissu(t),
              onRetirerPhoto: () => setState(() => t.photo = null),
              onRetirer: () => _retirerTissu(t),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _tissus.add(_TissuSaisi(const Tissu()))),
              icon: const Icon(Icons.add),
              label: const Text('Ajouter un tissu'),
            ),
          ),

          // ------------------------------------------------ Prix (administrateur seulement ;
          // pour un employé, le prix suit les modèles choisis, sans être affiché)
          if (voirFinances) _Titre('Prix'),
          if (voirFinances) Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _prix,
                  decoration: const InputDecoration(labelText: 'Prix total', suffixText: 'FCFA'),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() => _prixModifie = true),
                ),
              ),
              if (_c == null) ...[
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _avance,
                    decoration: const InputDecoration(labelText: 'Avance', suffixText: 'FCFA'),
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ],
          ),
          if (peutEncaisser && _c == null && _verse > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: ChoixMoyenPaiement(
                moyen: _moyenAvance,
                onChange: (m) => setState(() => _moyenAvance = m),
              ),
            ),
          if (voirFinances && _c != null && _verse > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Déjà versé : ${formatFcfa(_verse)} (détail sur la fiche de la commande)'),
            ),
          if (voirFinances && (lireMontant(_prix.text) ?? 0) > 0)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                'Reste à payer : ${formatFcfa((lireMontant(_prix.text) ?? 0) - _verse)}',
                style: theme.textTheme.titleSmall,
              ),
            ),

          // ------------------------------------------------ Livraison
          _Titre('Livraison'),
          if (dateLivraison == null)
            const LinearProgressIndicator()
          else
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.event_available, size: 32),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(formatDate(dateLivraison), style: theme.textTheme.titleLarge),
                              Text(_dateManuelle == null ? 'Date conseillée' : 'Date choisie par vous'),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (_dateManuelle == null && proposition != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        prise != null
                            ? 'À partir des mesures du ${formatDateCourte(prise.date)}'
                            : 'À partir de la date de commande',
                        style: theme.textTheme.bodySmall,
                      ),
                      for (final d in proposition.details)
                        Text('• $d', style: theme.textTheme.bodySmall),
                    ],
                    for (final a in avertissements)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.warning_amber, size: 18, color: theme.colorScheme.error),
                            const SizedBox(width: 6),
                            Expanded(child: Text(a, style: TextStyle(color: theme.colorScheme.error))),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _choisirDate(dateLivraison),
                          icon: const Icon(Icons.edit_calendar),
                          label: const Text('Choisir une autre date'),
                        ),
                        if (_dateManuelle != null && proposition != null)
                          TextButton(
                            onPressed: () => setState(() => _dateManuelle = null),
                            child: Text('Reprendre le ${formatDateCourte(proposition.date)}'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),

          const SizedBox(height: 16),
          TextField(
            controller: _note,
            decoration: const InputDecoration(labelText: 'Note (détails, finitions…)'),
            maxLines: 3,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            onPressed: (_enCours || dateLivraison == null) ? null : () => _enregistrer(dateLivraison),
            icon: const Icon(Icons.check),
            label: const Text('Enregistrer la commande'),
          ),
        ],
      ),
    );
  }
}

enum _SourceModele { catalogue, photo }

/// Tissu en cours de saisie (modifiable), converti en [Tissu] à l'enregistrement.
class _TissuSaisi {
  _TissuSaisi(Tissu t)
      : source = t.source,
        photo = t.photo,
        description = TextEditingController(text: t.description);

  final cle = UniqueKey();
  String source;
  String? photo;
  final TextEditingController description;

  Tissu get valeur => Tissu(source: source, photo: photo, description: description.text.trim());
}

class _CarteTissu extends StatelessWidget {
  const _CarteTissu({
    super.key,
    required this.numero,
    required this.tissu,
    required this.onSource,
    required this.onPhoto,
    required this.onRetirerPhoto,
    required this.onRetirer,
  });

  /// Numéro affiché quand il y a plusieurs tissus.
  final int? numero;
  final _TissuSaisi tissu;
  final ValueChanged<String> onSource;
  final VoidCallback onPhoto;
  final VoidCallback onRetirerPhoto;
  final VoidCallback onRetirer;

  @override
  Widget build(BuildContext context) {
    final photo = tissu.photo;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 4, 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (numero != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text('Tissu $numero', style: Theme.of(context).textTheme.titleSmall),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Photo : toucher pour agrandir, ou pour en prendre une.
                  GestureDetector(
                    onTap: photo == null ? onPhoto : () => voirPhoto(context, photo),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: PhotoLocale(photo, taille: 72, icone: Icons.add_a_photo),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SegmentedButton<String>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 'client', label: Text('Du client')),
                            ButtonSegment(value: 'atelier', label: Text('De l\'atelier')),
                          ],
                          selected: {tissu.source},
                          onSelectionChanged: (s) => onSource(s.first),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: tissu.description,
                          decoration: const InputDecoration(
                            labelText: 'Précision',
                            hintText: 'Doublure, wax bleu 3 m…',
                            isDense: true,
                          ),
                          textCapitalization: TextCapitalization.sentences,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Wrap(
              children: [
                TextButton.icon(
                  onPressed: onPhoto,
                  icon: const Icon(Icons.add_a_photo, size: 18),
                  label: Text(photo == null ? 'Photo du tissu' : 'Changer la photo'),
                ),
                if (photo != null)
                  TextButton.icon(
                    onPressed: onRetirerPhoto,
                    icon: const Icon(Icons.hide_image_outlined, size: 18),
                    label: const Text('Retirer la photo'),
                  ),
                TextButton.icon(
                  onPressed: onRetirer,
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Retirer ce tissu'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Catalogue en grandes cartes photo, qui défilent de gauche à droite.
/// Toucher : choisir ou retirer ; appui long : parcourir en grand.
class _CarrouselModeles extends StatelessWidget {
  const _CarrouselModeles({
    required this.modeles,
    required this.choisis,
    required this.onBasculer,
    required this.onVoir,
  });

  final List<Modele> modeles;
  final Set<int> choisis;
  final ValueChanged<Modele> onBasculer;
  final ValueChanged<int> onVoir;

  static const _largeur = 170.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SizedBox(
      height: _largeur + 66,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: modeles.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
        itemBuilder: (context, i) {
          final m = modeles[i];
          final choisi = choisis.contains(m.id);
          return SizedBox(
            width: _largeur,
            child: Card(
              key: ValueKey('modele-${m.id}'),
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              color: choisi ? scheme.primaryContainer : null,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(
                  color: choisi ? scheme.primary : scheme.outlineVariant,
                  width: choisi ? 3 : 1,
                ),
              ),
              child: InkWell(
                onTap: () => onBasculer(m),
                onLongPress: () => onVoir(i),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PhotoLocale(m.photoPrincipale, icone: Icons.checkroom),
                          if (choisi)
                            Positioned(
                              top: 6,
                              right: 6,
                              child: CircleAvatar(
                                radius: 15,
                                backgroundColor: scheme.primary,
                                child: Icon(Icons.check, size: 20, color: scheme.onPrimary),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(m.nom,
                              style: theme.textTheme.titleSmall,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          Text(
                            [m.categorie, if (m.delaiJours != null) '${m.delaiJours} j'].join(' · '),
                            style: theme.textTheme.bodySmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Le catalogue en plein écran : on glisse d'un modèle à l'autre, on voit
/// toutes ses photos, et on le choisit (ou le retire) sans quitter l'écran.
class _ParcourirModeles extends StatefulWidget {
  const _ParcourirModeles({
    required this.modeles,
    required this.depart,
    required this.choisis,
    required this.onBasculer,
  });

  final List<Modele> modeles;
  final int depart;

  /// Ensemble du formulaire : il est modifié par [onBasculer], on le relit.
  final Set<int> choisis;
  final ValueChanged<Modele> onBasculer;

  @override
  State<_ParcourirModeles> createState() => _ParcourirModelesState();
}

class _ParcourirModelesState extends State<_ParcourirModeles> {
  late final _pages = PageController(initialPage: widget.depart);
  late int _index = widget.depart;

  /// Photo affichée pour chaque modèle (n° de la photo).
  final _photoAffichee = <int, int>{};

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _aller(int delta) => _pages.animateToPage(_index + delta,
      duration: const Duration(milliseconds: 250), curve: Curves.easeOut);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final m = widget.modeles[_index];
    final choisi = widget.choisis.contains(m.id);
    final nbChoisis = widget.choisis.length;

    return Scaffold(
      appBar: AppBar(
        title: Text('Modèle ${_index + 1} / ${widget.modeles.length}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            style: TextButton.styleFrom(foregroundColor: scheme.onPrimary),
            child: Text(nbChoisis == 0 ? 'Fermer' : 'Terminé ($nbChoisis)'),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                PageView.builder(
                  controller: _pages,
                  itemCount: widget.modeles.length,
                  onPageChanged: (i) => setState(() => _index = i),
                  itemBuilder: (context, i) => _pageModele(widget.modeles[i], scheme),
                ),
                // Flèches pour qui ne pense pas à glisser.
                if (_index > 0)
                  Positioned(
                    left: 4,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton.filledTonal(
                        tooltip: 'Modèle précédent',
                        icon: const Icon(Icons.chevron_left, size: 32),
                        onPressed: () => _aller(-1),
                      ),
                    ),
                  ),
                if (_index < widget.modeles.length - 1)
                  Positioned(
                    right: 4,
                    top: 0,
                    bottom: 0,
                    child: Center(
                      child: IconButton.filledTonal(
                        tooltip: 'Modèle suivant',
                        icon: const Icon(Icons.chevron_right, size: 32),
                        onPressed: () => _aller(1),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(m.nom, style: theme.textTheme.titleLarge),
                  Text(
                    [
                      m.categorie,
                      if (m.delaiJours != null) 'délai ${m.delaiJours} jours',
                      if (m.photos.length > 1) '${m.photos.length} photos',
                    ].join(' · '),
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  choisi
                      ? OutlinedButton.icon(
                          key: const ValueKey('retirer-modele'),
                          onPressed: () => setState(() => widget.onBasculer(m)),
                          icon: const Icon(Icons.close),
                          label: const Text('Retirer ce modèle'),
                          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        )
                      : FilledButton.icon(
                          key: const ValueKey('choisir-modele'),
                          onPressed: () => setState(() => widget.onBasculer(m)),
                          icon: const Icon(Icons.check),
                          label: const Text('Choisir ce modèle'),
                          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                        ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Une page : la grande photo, et les miniatures s'il y en a plusieurs.
  Widget _pageModele(Modele m, ColorScheme scheme) {
    final n = (_photoAffichee[m.id] ?? 0).clamp(0, m.photos.isEmpty ? 0 : m.photos.length - 1);
    final photo = m.photos.isEmpty ? null : m.photos[n];
    final choisi = widget.choisis.contains(m.id);
    return Container(
      color: Colors.black,
      child: Column(
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  // Toucher la photo : la voir en très grand, avec zoom.
                  onTap: photo == null ? null : () => voirPhoto(context, photo),
                  child: PhotoLocale(photo, icone: Icons.checkroom, fit: BoxFit.contain),
                ),
                if (choisi)
                  Positioned(
                    top: 12,
                    right: 12,
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: scheme.primary,
                      child: Icon(Icons.check, size: 26, color: scheme.onPrimary),
                    ),
                  ),
              ],
            ),
          ),
          if (m.photos.length > 1)
            SizedBox(
              height: 72,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.all(8),
                itemCount: m.photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, j) => GestureDetector(
                  onTap: () => setState(() => _photoAffichee[m.id!] = j),
                  child: Container(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: j == n ? scheme.primary : Colors.white24,
                        width: j == n ? 3 : 1,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: PhotoLocale(m.photos[j], taille: 52),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Titre extends StatelessWidget {
  const _Titre(this.texte);

  final String texte;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 20, bottom: 8),
        child: Text(texte, style: Theme.of(context).textTheme.titleMedium),
      );
}
