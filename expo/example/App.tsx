import React, { useEffect, useState } from 'react';
import {
  StyleSheet,
  Text,
  View,
  Image,
  TouchableOpacity,
  SafeAreaView,
  ScrollView,
  Linking,
  ActivityIndicator,
} from 'react-native';
import { CrossPromote, type PromotionItem } from 'cross-promote-rn';

// 1. Initialize CrossPromote singleton
CrossPromote.init({
  baseUrl: 'https://promo.myportfolio.com',
  sourceAppId: 'app_rn_demo_001',
  deviceOs: 'ios',
  locale: 'en-US',
});

export default function App() {
  const [promotions, setPromotions] = useState<PromotionItem[]>([]);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    async function loadData() {
      try {
        const items = await CrossPromote.getPromotions();
        setPromotions(items);
      } finally {
        setLoading(false);
      }
    }
    loadData();
  }, []);

  const handleImpression = (promo: PromotionItem) => {
    CrossPromote.recordImpression({
      campaignId: promo.campaignId,
      targetAppId: promo.targetAppId,
    });
  };

  const handleClick = (promo: PromotionItem) => {
    CrossPromote.recordClick({
      campaignId: promo.campaignId,
      targetAppId: promo.targetAppId,
    });
    Linking.openURL(promo.clickUrl);
  };

  return (
    <SafeAreaView style={styles.container}>
      <Text style={styles.header}>House Ads Demo</Text>
      {loading ? (
        <ActivityIndicator size="large" color="#0284c7" />
      ) : (
        <ScrollView contentContainerStyle={styles.list}>
          {promotions.map((promo) => (
            <View
              key={promo.id}
              style={styles.card}
              onLayout={() => handleImpression(promo)}
            >
              {promo.iconUrl && (
                <Image source={{ uri: promo.iconUrl }} style={styles.icon} />
              )}
              <View style={styles.info}>
                <Text style={styles.title}>{promo.title}</Text>
                {promo.tagline && (
                  <Text style={styles.tagline}>{promo.tagline}</Text>
                )}
              </View>
              <TouchableOpacity
                style={styles.button}
                onPress={() => handleClick(promo)}
              >
                <Text style={styles.buttonText}>Get</Text>
              </TouchableOpacity>
            </View>
          ))}
        </ScrollView>
      )}
    </SafeAreaView>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, backgroundColor: '#f8fafc' },
  header: { fontSize: 24, fontWeight: 'bold', margin: 16, color: '#0f172a' },
  list: { padding: 16 },
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    backgroundColor: '#ffffff',
    padding: 16,
    borderRadius: 12,
    marginBottom: 12,
    shadowColor: '#000',
    shadowOpacity: 0.05,
    shadowRadius: 6,
    elevation: 2,
  },
  icon: { width: 48, height: 48, borderRadius: 10, marginRight: 12 },
  info: { flex: 1 },
  title: { fontSize: 16, fontWeight: '600', color: '#0f172a' },
  tagline: { fontSize: 13, color: '#64748b', marginTop: 2 },
  button: {
    backgroundColor: '#0284c7',
    paddingVertical: 8,
    paddingHorizontal: 16,
    borderRadius: 8,
  },
  buttonText: { color: '#ffffff', fontWeight: '600', fontSize: 14 },
});
