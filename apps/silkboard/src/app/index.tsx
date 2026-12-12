import { StyleSheet, Text, View, useColorScheme } from 'react-native';

import { env } from '@/lib/env';

const COLUMNS = [
  { title: 'To do', cards: ['Plan the weekend', 'Book flights'] },
  { title: 'Doing', cards: ['Pack bags'] },
  { title: 'Done', cards: ['Renew passport'] },
];

export default function Home() {
  const dark = useColorScheme() === 'dark';
  const c = dark ? colors.dark : colors.light;

  return (
    <View style={[styles.screen, { backgroundColor: c.bg }]}>
      <Text accessibilityRole="header" style={[styles.title, { color: c.text }]}>
        Silkboard
      </Text>
      <Text style={[styles.tagline, { color: c.muted }]}>
        Free, private boards for everything you&apos;re working on.
      </Text>

      <View style={styles.board} accessibilityLabel="Example board">
        {COLUMNS.map((col) => (
          <View key={col.title} style={[styles.column, { backgroundColor: c.column }]}>
            <Text style={[styles.columnTitle, { color: c.text }]}>{col.title}</Text>
            {col.cards.map((card) => (
              <View key={card} style={[styles.card, { backgroundColor: c.card }]}>
                <Text style={{ color: c.text }}>{card}</Text>
              </View>
            ))}
          </View>
        ))}
      </View>

      <Text testID="env-status" style={[styles.status, { color: c.muted }]}>
        {env ? 'Connected to backend' : 'Backend not configured'}
      </Text>
    </View>
  );
}

const colors = {
  light: { bg: '#F7F5F2', text: '#1C1B1A', muted: '#6B6660', column: '#EAE6E0', card: '#FFFFFF' },
  dark: { bg: '#141312', text: '#F2EFEA', muted: '#A39D95', column: '#22201E', card: '#2E2B28' },
};

const styles = StyleSheet.create({
  screen: { flex: 1, alignItems: 'center', justifyContent: 'center', padding: 24, gap: 12 },
  title: { fontSize: 40, fontWeight: '700', letterSpacing: -0.5 },
  tagline: { fontSize: 16, textAlign: 'center', maxWidth: 360 },
  board: {
    flexDirection: 'row',
    gap: 12,
    marginTop: 24,
    flexWrap: 'wrap',
    justifyContent: 'center',
  },
  column: { width: 160, borderRadius: 12, padding: 10, gap: 8 },
  columnTitle: { fontWeight: '600', marginBottom: 2 },
  card: { borderRadius: 8, padding: 10 },
  status: { marginTop: 24, fontSize: 12 },
});
