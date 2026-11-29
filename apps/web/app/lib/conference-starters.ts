/** Ready-made information cards an organizer can start from and edit. Icons are from the API's INFO_ICONS. */
export interface Starter {
  key: 'wifi' | 'arrival' | 'hotel' | 'dress' | 'about';
  icon: string;
  title: string;
  titleMy: string;
  body: string;
  bodyMy: string;
}

export const STARTERS: Starter[] = [
  {
    key: 'wifi',
    icon: 'wifi',
    title: 'Wi-Fi',
    titleMy: 'ဝိုင်ဖိုင်',
    body: 'Network name:\nPassword:',
    bodyMy: 'ကွန်ရက်အမည်:\nစကားဝှက်:',
  },
  {
    key: 'arrival',
    icon: 'arrival',
    title: 'Arrival and transfers',
    titleMy: 'ရောက်ရှိခြင်းနှင့် ယာဉ်စီစဉ်မှု',
    body: 'How to get to the venue, where to be dropped off, and when shuttles run.',
    bodyMy: 'ပွဲတည်နေရာသို့ သွားရောက်ပုံ၊ ဆင်းရမည့်နေရာနှင့် ကားများ ထွက်ခွာမည့်အချိန်များ။',
  },
  {
    key: 'hotel',
    icon: 'hotel',
    title: 'Hotel and venues',
    titleMy: 'ဟိုတယ်နှင့် ပွဲနေရာများ',
    body: 'Where guests stay and where each part of the programme takes place.',
    bodyMy: 'ဧည့်သည်များ တည်းခိုမည့်နေရာနှင့် အစီအစဉ်တစ်ခုချင်း ကျင်းပမည့်နေရာများ။',
  },
  {
    key: 'dress',
    icon: 'dress',
    title: 'What to wear',
    titleMy: 'ဝတ်ဆင်ရန်',
    body: 'Dress code for each day or event.',
    bodyMy: 'နေ့တစ်နေ့ချင်း သို့မဟုတ် အစီအစဉ်တစ်ခုချင်းအတွက် ဝတ်ဆင်ရမည့် အမျိုးအစား။',
  },
  {
    key: 'about',
    icon: 'info',
    title: 'About the event',
    titleMy: 'ပွဲအကြောင်း',
    body: 'A short welcome and what to expect.',
    bodyMy: 'ကြိုဆိုစကားနှင့် မျှော်လင့်ထားနိုင်သည့်အရာများ။',
  },
];

export const INFO_ICONS = ['wifi', 'arrival', 'hotel', 'dress', 'info', 'food', 'map', 'parking', 'schedule', 'star', 'emergency', 'team'] as const;
