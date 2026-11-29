export interface TicketTypeDto {
  id: string;
  name: string;
  nameMy: string | null;
  /** Price right now (after any timed step). */
  priceMmk: number;
  basePriceMmk?: number;
  nextPrice?: { priceMmk: number; startsAt: string } | null;
  /** Organizer view only: every timed step, past and future. */
  priceSteps?: { startsAt: string; priceMmk: number }[];
  quota: number;
  remaining: number;
  sold?: number;
  maxPerOrder: number;
  deliveryMode: string;
}

export interface EventDto {
  id: string;
  slug: string;
  status: string;
  title: string;
  titleMy: string | null;
  summary: string | null;
  summaryMy: string | null;
  description?: string | null;
  descriptionMy?: string | null;
  rejectionReason?: string | null;
  coverImageKey: string | null;
  coverImageUrl: string | null;
  format: string;
  visibility: string;
  isFree: boolean;
  minPriceMmk: number | null;
  startsAt: string;
  endsAt: string;
  publishedAt: string | null;
  category: { id: string; slug: string; nameEn: string; nameMy: string | null };
  venue: {
    name: string;
    nameMy: string | null;
    address: string | null;
    city: string;
    mapUrl?: string | null;
    directions?: string | null;
    directionsMy?: string | null;
    latitude?: number | null;
    longitude?: number | null;
  } | null;
  organization: { id: string; name: string; slug: string; kycStatus: string; logoUrl?: string | null };
  ageMin?: number | null;
  dressCode?: string | null;
  dressCodeMy?: string | null;
  languages?: string | null;
  languagesMy?: string | null;
  parking?: string | null;
  parkingMy?: string | null;
  accessibility?: string | null;
  accessibilityMy?: string | null;
  whatToBring?: string | null;
  whatToBringMy?: string | null;
  terms?: string | null;
  termsMy?: string | null;
  refundPolicy?: string | null;
  refundPolicyMy?: string | null;
  transfersEnabled?: boolean;
  transferCutoffHours?: number;
  sessions?: {
    id: string; title: string; titleMy: string | null; description: string | null; descriptionMy: string | null; location: string | null; startsAt: string; endsAt: string;
    // Conference guide only (switch on)
    kind?: string | null; kindMy?: string | null; dressCode?: string | null; dressCodeMy?: string | null; doorsAt?: string | null;
    note?: string | null; noteMy?: string | null; groupIds?: string[]; performerIds?: string[];
  }[];
  performers?: { id: string; name: string; nameMy: string | null; role: string | null; roleMy: string | null; bio: string | null; bioMy: string | null; photoKey: string | null; photoUrl: string | null }[];
  media?: { id: string; key: string; url: string; caption: string | null; captionMy: string | null }[];
  faqs?: { id: string; question: string; questionMy: string | null; answer: string; answerMy: string | null }[];
  /** Conference guide switch. The fields below are present only when it is on (organizer view: every card). */
  conferenceGuide?: boolean;
  groups?: GuideGroupDto[];
  dayNotes?: { day: string; title: string | null; titleMy: string | null; body: string; bodyMy: string | null }[];
  infoCards?: InfoCardDto[];
  ticketTypes: TicketTypeDto[];
  groupDiscounts?: { minQuantity: number; percentBp: number }[];
  /** Set when the event has a venue seat map */
  seating?: { seatMapVersionId: string; venueName: string | null } | null;
  soldOut: boolean;
}

export interface CategoryDto {
  id: string;
  slug: string;
  nameEn: string;
  nameMy: string | null;
  children: { id: string; slug: string; nameEn: string; nameMy: string | null }[];
}

export interface GuideGroupDto {
  id: string;
  name: string;
  nameMy: string | null;
  color: string | null;
  /** Organizer view only */
  ticketTypeIds?: string[];
}

export interface InfoCardDto {
  id: string;
  kind: 'CARD' | 'EMERGENCY' | 'CONTACT';
  icon: string;
  title: string;
  titleMy: string | null;
  body: string | null;
  bodyMy: string | null;
  phones: { label: string; labelMy: string; number: string }[];
  isPublic: boolean;
}
