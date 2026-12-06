#if defined(__ANDROID__) && defined(LINGORA_OPENCV_BACKEND)

#include <jni.h>

#include <opencv2/core.hpp>
#include <opencv2/imgcodecs.hpp>
#include <opencv2/imgproc.hpp>
#include <opencv2/photo.hpp>

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <vector>

namespace {

std::string read_jstring(JNIEnv* env, jstring value) {
    if (value == nullptr) return {};
    const char* bytes = env->GetStringUTFChars(value, nullptr);
    if (bytes == nullptr) {
        throw std::runtime_error("Could not read a string argument.");
    }
    std::string text(bytes);
    env->ReleaseStringUTFChars(value, bytes);
    return text;
}

void throw_illegal_state(JNIEnv* env, const char* message) {
    jclass cls = env->FindClass("java/lang/IllegalStateException");
    if (cls != nullptr) {
        env->ThrowNew(cls, message != nullptr ? message : "OpenCV operation failed.");
        env->DeleteLocalRef(cls);
    }
}

cv::Mat apply_lab_clahe(const cv::Mat& src, double clip_limit) {
    cv::Mat lab;
    cv::cvtColor(src, lab, cv::COLOR_BGR2Lab);
    std::vector<cv::Mat> channels;
    cv::split(lab, channels);
    if (channels.size() != 3) {
        return src.clone();
    }
    const double clamped = std::clamp(clip_limit, 1.0, 6.0);
    cv::Ptr<cv::CLAHE> clahe = cv::createCLAHE(clamped, cv::Size(8, 8));
    cv::Mat clahe_l;
    clahe->apply(channels[0], clahe_l);
    channels[0] = clahe_l;
    cv::merge(channels, lab);
    cv::Mat enhanced;
    cv::cvtColor(lab, enhanced, cv::COLOR_Lab2BGR);
    return enhanced;
}

} // namespace

extern "C" JNIEXPORT jboolean JNICALL
Java_app_lingora_lingora_1ai_OpenCvImageProcessor_nativeEnsureOpenCv(
    JNIEnv*,
    jobject) {
    return JNI_TRUE;
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_OpenCvImageProcessor_nativeInpaintTextRegions(
    JNIEnv* env,
    jobject,
    jstring image_path_arg,
    jdoubleArray flat_points_arg,
    jintArray poly_counts_arg,
    jstring output_path_arg,
    jdouble radius_arg,
    jint dilate_px_arg) {
    try {
        const std::string image_path = read_jstring(env, image_path_arg);
        const std::string output_path = read_jstring(env, output_path_arg);
        cv::Mat src = cv::imread(image_path, cv::IMREAD_COLOR);
        if (src.empty()) {
            throw std::runtime_error("Could not decode image for inpainting: " + image_path);
        }

        cv::Mat mask = cv::Mat::zeros(src.rows, src.cols, CV_8UC1);
        std::vector<std::vector<cv::Point>> polys;
        if (flat_points_arg != nullptr && poly_counts_arg != nullptr) {
            const jsize count_len = env->GetArrayLength(poly_counts_arg);
            const jsize pts_len = env->GetArrayLength(flat_points_arg);
            std::vector<jint> counts(static_cast<size_t>(count_len));
            std::vector<jdouble> coords(static_cast<size_t>(pts_len));
            if (count_len > 0) {
                env->GetIntArrayRegion(poly_counts_arg, 0, count_len, counts.data());
            }
            if (pts_len > 0) {
                env->GetDoubleArrayRegion(flat_points_arg, 0, pts_len, coords.data());
            }

            size_t coord_offset = 0;
            const int max_x = std::max(0, src.cols - 1);
            const int max_y = std::max(0, src.rows - 1);
            for (jint pt_count : counts) {
                if (pt_count <= 0) continue;
                const size_t needed = static_cast<size_t>(pt_count) * 2;
                if (coord_offset + needed > coords.size()) break;
                if (pt_count >= 3) {
                    std::vector<cv::Point> poly;
                    poly.reserve(static_cast<size_t>(pt_count));
                    for (jint i = 0; i < pt_count; ++i) {
                        const double rx = coords[coord_offset + static_cast<size_t>(i) * 2];
                        const double ry = coords[coord_offset + static_cast<size_t>(i) * 2 + 1];
                        const int px = static_cast<int>(std::llround(
                            std::clamp(rx, 0.0, static_cast<double>(max_x))));
                        const int py = static_cast<int>(std::llround(
                            std::clamp(ry, 0.0, static_cast<double>(max_y))));
                        poly.emplace_back(px, py);
                    }
                    polys.push_back(std::move(poly));
                }
                coord_offset += needed;
            }
        }
        if (!polys.empty()) {
            cv::fillPoly(mask, polys, cv::Scalar(255.0));
        }

        const int clamped_dilate = std::clamp<int>(dilate_px_arg, 1, 32);
        const int k = (clamped_dilate * 2) + 1;
        cv::Mat kernel = cv::getStructuringElement(cv::MORPH_ELLIPSE, cv::Size(k, k));
        cv::Mat dilated;
        cv::dilate(mask, dilated, kernel);

        const double clamped_radius = std::clamp<double>(radius_arg, 1.0, 20.0);
        cv::Mat dst;
        cv::inpaint(src, dilated, dst, clamped_radius, cv::INPAINT_TELEA);

        if (!cv::imwrite(output_path, dst)) {
            throw std::runtime_error("Failed to write inpainted image to " + output_path);
        }
        return env->NewStringUTF(output_path.c_str());
    } catch (const std::exception& error) {
        throw_illegal_state(env, error.what());
        return nullptr;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_OpenCvImageProcessor_nativeEnhanceForOcr(
    JNIEnv* env,
    jobject,
    jstring image_path_arg,
    jstring output_path_arg,
    jboolean auto_enhance_arg,
    jboolean force_illumination_arg,
    jdouble clip_limit_arg,
    jdoubleArray out_doubles_arg,
    jbooleanArray out_bools_arg) {
    try {
        const std::string image_path = read_jstring(env, image_path_arg);
        const std::string output_path = read_jstring(env, output_path_arg);
        const bool auto_enhance = auto_enhance_arg == JNI_TRUE;
        const bool force_illumination = force_illumination_arg == JNI_TRUE;

        cv::Mat src = cv::imread(image_path, cv::IMREAD_COLOR);
        if (src.empty()) {
            throw std::runtime_error("Could not decode image for OCR enhancement: " + image_path);
        }

        const int orig_w = src.cols;
        const int orig_h = src.rows;
        const int max_side = std::max(orig_w, orig_h);
        const int min_side = std::min(orig_w, orig_h);

        cv::Mat eval_src;
        if (max_side > 960) {
            const double ratio = 960.0 / static_cast<double>(max_side);
            cv::resize(
                src,
                eval_src,
                cv::Size(
                    static_cast<int>(std::llround(orig_w * ratio)),
                    static_cast<int>(std::llround(orig_h * ratio))),
                0.0,
                0.0,
                cv::INTER_AREA);
        } else {
            eval_src = src;
        }

        cv::Mat eval_gray;
        cv::cvtColor(eval_src, eval_gray, cv::COLOR_BGR2GRAY);

        cv::Mat laplacian;
        cv::Laplacian(eval_gray, laplacian, CV_64F);
        cv::Scalar lap_mean;
        cv::Scalar lap_std;
        cv::meanStdDev(laplacian, lap_mean, lap_std);
        const double sharpness_score = lap_std[0] * lap_std[0];

        cv::Scalar luma_mean;
        cv::Scalar luma_std;
        cv::meanStdDev(eval_gray, luma_mean, luma_std);
        const double mean_luma = luma_mean[0];
        const double contrast_std = luma_std[0];

        const bool is_severely_blurry = sharpness_score < 22.0;
        const bool is_blurry = sharpness_score < 85.0;
        const bool is_low_contrast_or_dark =
            mean_luma < 85.0 || mean_luma > 215.0 || contrast_std < 38.0;
        const bool needs_upscale = auto_enhance && min_side < 720 && max_side < 1600;

        std::vector<std::string> steps;
        double scale_factor = 1.0;
        bool enhanced = false;
        std::string final_path = image_path;

        if (auto_enhance || force_illumination) {
            cv::Mat working = src.clone();
            if (needs_upscale) {
                const double candidate_scale = std::min(2.0, 1920.0 / static_cast<double>(max_side));
                if (candidate_scale >= 1.25) {
                    cv::Mat upscaled;
                    cv::resize(
                        working,
                        upscaled,
                        cv::Size(
                            static_cast<int>(std::llround(orig_w * candidate_scale)),
                            static_cast<int>(std::llround(orig_h * candidate_scale))),
                        0.0,
                        0.0,
                        cv::INTER_CUBIC);
                    working = std::move(upscaled);
                    scale_factor = candidate_scale;
                    steps.emplace_back("upscale");
                }
            }

            if (force_illumination || (auto_enhance && is_low_contrast_or_dark)) {
                working = apply_lab_clahe(working, clip_limit_arg);
                steps.emplace_back("clahe");
            }

            if (auto_enhance && is_blurry) {
                cv::Mat denoised;
                cv::Mat blurred;
                cv::Mat sharpened;
                cv::bilateralFilter(working, denoised, 5, 35.0, 35.0);
                cv::GaussianBlur(denoised, blurred, cv::Size(0, 0), 1.2);
                cv::addWeighted(denoised, 1.45, blurred, -0.45, 0.0, sharpened);
                working = std::move(sharpened);
                steps.emplace_back("denoise_sharpen");
            }

            if (!steps.empty()) {
                if (!cv::imwrite(output_path, working)) {
                    throw std::runtime_error("Failed to write OCR-enhanced image to " + output_path);
                }
                enhanced = true;
                final_path = output_path;
            }
        }

        if (out_doubles_arg != nullptr && env->GetArrayLength(out_doubles_arg) >= 4) {
            jdouble vals[4] = {scale_factor, sharpness_score, mean_luma, contrast_std};
            env->SetDoubleArrayRegion(out_doubles_arg, 0, 4, vals);
        }
        if (out_bools_arg != nullptr && env->GetArrayLength(out_bools_arg) >= 3) {
            jboolean bvals[3] = {
                static_cast<jboolean>(enhanced ? JNI_TRUE : JNI_FALSE),
                static_cast<jboolean>(is_blurry ? JNI_TRUE : JNI_FALSE),
                static_cast<jboolean>(is_severely_blurry ? JNI_TRUE : JNI_FALSE),
            };
            env->SetBooleanArrayRegion(out_bools_arg, 0, 3, bvals);
        }

        std::string payload = final_path + "\n";
        for (size_t i = 0; i < steps.size(); ++i) {
            if (i > 0) payload += ",";
            payload += steps[i];
        }
        return env->NewStringUTF(payload.c_str());
    } catch (const std::exception& error) {
        throw_illegal_state(env, error.what());
        return nullptr;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_OpenCvImageProcessor_nativeCorrectIllumination(
    JNIEnv* env,
    jobject,
    jstring image_path_arg,
    jstring output_path_arg,
    jdouble clip_limit_arg) {
    try {
        const std::string image_path = read_jstring(env, image_path_arg);
        const std::string output_path = read_jstring(env, output_path_arg);
        cv::Mat src = cv::imread(image_path, cv::IMREAD_COLOR);
        if (src.empty()) {
            throw std::runtime_error("Could not decode image for illumination correction: " + image_path);
        }
        cv::Mat enhanced = apply_lab_clahe(src, clip_limit_arg);
        if (!cv::imwrite(output_path, enhanced)) {
            throw std::runtime_error("Failed to write illumination-corrected image to " + output_path);
        }
        return env->NewStringUTF(output_path.c_str());
    } catch (const std::exception& error) {
        throw_illegal_state(env, error.what());
        return nullptr;
    }
}

extern "C" JNIEXPORT jstring JNICALL
Java_app_lingora_lingora_1ai_OpenCvImageProcessor_nativeDeskewPerspective(
    JNIEnv* env,
    jobject,
    jstring image_path_arg,
    jdoubleArray quad_arg,
    jstring output_path_arg) {
    try {
        const std::string image_path = read_jstring(env, image_path_arg);
        const std::string output_path = read_jstring(env, output_path_arg);
        if (quad_arg == nullptr || env->GetArrayLength(quad_arg) != 8) {
            throw std::runtime_error("Perspective deskew requires exactly 4 quad corners.");
        }
        jdouble raw[8]{};
        env->GetDoubleArrayRegion(quad_arg, 0, 8, raw);

        cv::Mat src = cv::imread(image_path, cv::IMREAD_COLOR);
        if (src.empty()) {
            throw std::runtime_error("Could not decode image for perspective deskew: " + image_path);
        }

        std::array<cv::Point2f, 4> pts;
        for (size_t i = 0; i < 4; ++i) {
            pts[i] = cv::Point2f(static_cast<float>(raw[i * 2]), static_cast<float>(raw[i * 2 + 1]));
        }
        auto tl = *std::min_element(pts.begin(), pts.end(), [](const auto& a, const auto& b) {
            return (a.x + a.y) < (b.x + b.y);
        });
        auto br = *std::max_element(pts.begin(), pts.end(), [](const auto& a, const auto& b) {
            return (a.x + a.y) < (b.x + b.y);
        });
        auto tr = *std::min_element(pts.begin(), pts.end(), [](const auto& a, const auto& b) {
            return (a.y - a.x) < (b.y - b.x);
        });
        auto bl = *std::max_element(pts.begin(), pts.end(), [](const auto& a, const auto& b) {
            return (a.y - a.x) < (b.y - b.x);
        });

        const double width_top = std::hypot(tr.x - tl.x, tr.y - tl.y);
        const double width_bottom = std::hypot(br.x - bl.x, br.y - bl.y);
        const double height_right = std::hypot(br.x - tr.x, br.y - tr.y);
        const double height_left = std::hypot(bl.x - tl.x, bl.y - tl.y);
        const int out_width = std::max<int>(1, static_cast<int>(std::llround(std::max(width_top, width_bottom))));
        const int out_height = std::max<int>(1, static_cast<int>(std::llround(std::max(height_right, height_left))));

        std::vector<cv::Point2f> src_pts{tl, tr, br, bl};
        std::vector<cv::Point2f> dst_pts{
            cv::Point2f(0.0f, 0.0f),
            cv::Point2f(static_cast<float>(out_width - 1), 0.0f),
            cv::Point2f(static_cast<float>(out_width - 1), static_cast<float>(out_height - 1)),
            cv::Point2f(0.0f, static_cast<float>(out_height - 1)),
        };
        cv::Mat transform = cv::getPerspectiveTransform(src_pts, dst_pts);
        cv::Mat warped;
        cv::warpPerspective(src, warped, transform, cv::Size(out_width, out_height), cv::INTER_CUBIC);
        if (!cv::imwrite(output_path, warped)) {
            throw std::runtime_error("Failed to write deskewed image to " + output_path);
        }
        return env->NewStringUTF(output_path.c_str());
    } catch (const std::exception& error) {
        throw_illegal_state(env, error.what());
        return nullptr;
    }
}

#endif
