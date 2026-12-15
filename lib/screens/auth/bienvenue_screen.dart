import 'package:flutter/material.dart';

import '../../core/icons/app_icons.dart';

/// Carrousel de bienvenue affiché lors d'une première installation, avant la connexion.
class BienvenueScreen extends StatefulWidget {
  const BienvenueScreen({super.key, required this.onTermine});

  /// Appelé lorsque l'utilisateur passe ou termine la présentation.
  final VoidCallback onTermine;

  @override
  State<BienvenueScreen> createState() => _BienvenueScreenState();
}

class _BienvenueScreenState extends State<BienvenueScreen> {
  final _pageController = PageController();
  int _page = 0;

  static const _slides = [
    _SlideBienvenue(
      icone: AppIcons.measures,
      badge: 'Hors-ligne d\'abord',
      titre: 'Clients & mesures sur mesure',
      description:
          'Enregistrez vos clients, leurs gabarits homme, femme ou enfant et tout '
          'l\'historique de leurs mesures, même sans connexion Internet.',
    ),
    _SlideBienvenue(
      icone: AppIcons.navOrdersActive,
      badge: 'Suivi d\'atelier',
      titre: 'Commandes, agenda & tickets QR',
      description:
          'Suivez chaque tenue de la coupe à la livraison, calculez automatiquement '
          'les dates de remise et imprimez des reçus avec étiquette QR.',
    ),
    _SlideBienvenue(
      icone: Icons.qr_code_2,
      badge: 'Multi-appareils',
      titre: 'Partagez l\'atelier avec votre équipe',
      description:
          'Liez les téléphones de vos employés en scannant un QR code et choisissez '
          'leurs permissions exactes (prix, encaissements, suppressions).',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  void _suivant() {
    if (_page < _slides.length - 1) {
      _pageController.nextPage(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      widget.onTermine();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final estDerniere = _page == _slides.length - 1;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            // Barre supérieure : marque + bouton Passer
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Row(
                children: [
                  Icon(AppIcons.store, color: scheme.primary, size: 22),
                  const SizedBox(width: 8),
                  Text(
                    'Tail Pro',
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const Spacer(),
                  if (!estDerniere)
                    TextButton(
                      onPressed: widget.onTermine,
                      child: const Text('Passer'),
                    ),
                ],
              ),
            ),

            // Pages du carrousel
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                itemCount: _slides.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, index) => _VueSlide(slide: _slides[index]),
              ),
            ),

            // Indicateurs + bouton Suivant / Commencer
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      for (var i = 0; i < _slides.length; i++)
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 220),
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          height: 8,
                          width: i == _page ? 26 : 8,
                          decoration: BoxDecoration(
                            color: i == _page
                                ? scheme.primary
                                : scheme.outlineVariant,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _suivant,
                    icon: Icon(estDerniere ? Icons.login_outlined : Icons.arrow_forward),
                    label: Text(estDerniere ? 'Commencer' : 'Suivant'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SlideBienvenue {
  const _SlideBienvenue({
    required this.icone,
    required this.badge,
    required this.titre,
    required this.description,
  });

  final IconData icone;
  final String badge;
  final String titre;
  final String description;
}

class _VueSlide extends StatelessWidget {
  const _VueSlide({required this.slide});

  final _SlideBienvenue slide;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 112,
                height: 112,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: scheme.primary.withValues(alpha: 0.25),
                    width: 2,
                  ),
                ),
                child: Icon(
                  slide.icone,
                  size: 52,
                  color: scheme.onPrimaryContainer,
                ),
              ),
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(
                  color: scheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  slide.badge,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSecondaryContainer,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                slide.titre,
                style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              Text(
                slide.description,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                  height: 1.45,
                ),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
