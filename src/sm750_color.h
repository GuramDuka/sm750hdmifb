/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * Per-channel colour correction for the RGB565 bbdither lookup tables.
 *
 * The bbdither backend quantises every 8-bit input byte through a lookup
 * table indexed by that byte, so a tone curve applied to the index costs
 * nothing per pixel. This header holds the curve and the table builder so
 * the shipped code and the host gate compile the same arithmetic.
 *
 * Callers must provide the u8 type: linux/types.h in the kernel, a stub in
 * the host gate. No kernel header is needed here.
 */
#ifndef SM750_COLOR_H
#define SM750_COLOR_H

#define SM750_COLOR_POSITION_COUNT 64
#define SM750_COLOR_VALUE_COUNT 256

/*
 * Neutral settings. dither_green_gain is the green percent, composed with
 * color_gain_green, so the neutral value is 100 just like the RGB gains.
 */
#define SM750_COLOR_NEUTRAL { \
	.brightness = 0, .contrast = 0, \
	.gain_red = 100, .gain_green = 100, .gain_blue = 100, \
	.green_percent = 100, \
}

struct sm750_color {
	int brightness;		/* -100..100, 0 neutral */
	int contrast;		/* -100..100, 0 neutral */
	int gain_red;		/* 50..150, 100 neutral */
	int gain_green;		/* 50..150, 100 neutral */
	int gain_blue;		/* 50..150, 100 neutral */
	int green_percent;	/* dither_green_gain, 0..100, 100 neutral */
};

/* 8x8 Bayer ranks, shared by the dither tables and the host gate. */
static const u8 sm750_color_bbdither8[64] = {
	18, 52, 21, 60, 28,  7, 48, 32, 35,  6, 41, 10, 36, 56, 14, 61,
	27, 57, 24, 53, 17, 31, 49,  3, 45, 11, 37,  2, 46,  8, 33, 30,
	16, 50, 22, 59, 25, 54, 20, 58, 40,  5, 42, 12, 39,  4, 43,  9,
	26, 63, 23, 51, 19, 62, 15, 55, 47, 13, 38,  0, 44, 29, 34,  1,
};

/*
 * Fixed order: gain percent, then a brightness offset, then contrast around
 * the 128 pivot, then one clamp to 0..255. Brightness is a percentage of
 * full scale (-100 black, +100 white); contrast scales the distance from
 * 128 (-100 flattens to mid grey, +100 doubles it). All integer math.
 */
static inline int sm750_color_tone(int value, int gain_percent,
				   int brightness, int contrast)
{
	int scaled = (value * gain_percent + 50) / 100;
	int delta;

	scaled += brightness * 255 / 100;
	delta = scaled - 128;
	scaled = 128 + delta * (100 + contrast) / 100;
	if (scaled < 0)
		return 0;
	if (scaled > 255)
		return 255;
	return scaled;
}

/* Ordered quantiser: 255 steps to max_code with the rank as the threshold. */
static inline u8 sm750_color_quantise(int value, unsigned int threshold,
				      unsigned int max_code)
{
	unsigned int scaled = value * max_code;
	unsigned int q = scaled / 255;
	unsigned int rem = scaled % 255;
	unsigned int midpoint = (2 * threshold + 1) * 255;

	if (rem * 128 > midpoint && q < max_code)
		q++;
	return q;
}

/*
 * Fill the three tables indexed by the input byte. Red and blue need separate
 * 5-bit tables because each channel has its own gain; green carries both
 * color_gain_green and dither_green_gain.
 */
static inline void sm750_color_build_tables(u8 (*quantise5_red)[256],
					    u8 (*quantise5_blue)[256],
					    u8 (*quantise6_green)[256],
					    const struct sm750_color *color)
{
	unsigned int position;
	int green_gain = color->gain_green * color->green_percent / 100;

	for (position = 0; position < SM750_COLOR_POSITION_COUNT; position++) {
		unsigned int threshold = sm750_color_bbdither8[position];
		unsigned int value;

		for (value = 0; value < SM750_COLOR_VALUE_COUNT; value++) {
			int red = sm750_color_tone(value, color->gain_red,
						   color->brightness,
						   color->contrast);
			int green = sm750_color_tone(value, green_gain,
						     color->brightness,
						     color->contrast);
			int blue = sm750_color_tone(value, color->gain_blue,
						    color->brightness,
						    color->contrast);

			quantise5_red[position][value] =
				sm750_color_quantise(red, threshold, 31);
			quantise5_blue[position][value] =
				sm750_color_quantise(blue, threshold, 31);
			quantise6_green[position][value] =
				sm750_color_quantise(green, threshold, 63);
		}
	}
}

#endif /* SM750_COLOR_H */
