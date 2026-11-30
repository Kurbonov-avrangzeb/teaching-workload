// Material widgets are bundled with the SDK used by this build.
// ignore_for_file: deprecated_member_use

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'workload.dart';

class HourPanel extends StatelessWidget {
  const HourPanel({
    super.key,
    required this.title,
    required this.hours,
    this.primary = false,
  });
  final String title;
  final Hours hours;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme;
    final fg = primary ? color.onPrimaryContainer : color.onSurface;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: primary ? color.primaryContainer : color.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: primary ? null : Border.all(color: color.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(color: fg),
            ),
            const SizedBox(height: 4),
            Text(
              hoursText(hours.year),
              style: theme.textTheme.headlineMedium?.copyWith(
                color: fg,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 2),
            Text('За учебный год', style: TextStyle(color: fg)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 24,
              runSpacing: 8,
              children: [
                Text(
                  'I полугодие · ${hoursText(hours.first)}',
                  style: TextStyle(color: fg),
                ),
                Text(
                  'II полугодие · ${hoursText(hours.second)}',
                  style: TextStyle(color: fg),
                ),
              ],
            ),
            if (hours.unknown > 0) ...[
              const SizedBox(height: 8),
              Text(
                'Без разбивки · ${hoursText(hours.unknown)}',
                style: TextStyle(color: fg),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class BalanceMetrics extends StatelessWidget {
  const BalanceMetrics({
    super.key,
    required this.vacant,
    required this.remaining,
  });
  final int vacant;
  final int remaining;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final theme = Theme.of(context);
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      final width = constraints.maxWidth >= 300 * math.max(1, scale)
          ? (constraints.maxWidth - 12) / 2
          : constraints.maxWidth;
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final (title, value, icon) in [
            ('Вакантно', vacant, Icons.person_search_outlined),
            ('Не распределено', remaining, Icons.pending_actions_outlined),
          ])
            SizedBox(
              width: width,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(icon, size: 20, color: theme.colorScheme.primary),
                      const SizedBox(height: 8),
                      Text(hoursText(value), style: theme.textTheme.titleLarge),
                      Text(title),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12, bottom: 4),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );
}
