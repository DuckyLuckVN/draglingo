import Foundation

/// Common app labels that translators get wrong without context. Matches whole texts only.
enum Glossary {
    static func translation(of text: String, _ direction: Direction) -> String? {
        var label = text.trimmingCharacters(in: .whitespaces)
        let ending = label.hasSuffix("...") ? "..." : label.hasSuffix("…") ? "…" : label.hasSuffix(":") ? ":" : ""
        label.removeLast(ending.count)
        let table = direction == .englishToVietnamese ? englishToVietnamese : vietnameseToEnglish
        guard let match = table[normalized(label)] else { return nil }
        let isAllCaps = label.count > 2 && label == label.uppercased()
        return (isAllCaps ? match.uppercased() : match) + ending
    }

    private static func normalized(_ text: String) -> String {
        text.lowercased().precomposedStringWithCanonicalMapping
    }

    private static let englishToVietnamese = Dictionary(uniqueKeysWithValues: pairs.map { (normalized($0.0), $0.1) })
    // The first pair wins when several English labels share one translation.
    private static let vietnameseToEnglish = Dictionary(pairs.map { (normalized($0.1), $0.0) }, uniquingKeysWith: { first, _ in first })

    static let pairs = [
        ("Log out", "Đăng xuất"), ("Logout", "Đăng xuất"), ("Sign out", "Đăng xuất"),
        ("Log in", "Đăng nhập"), ("Login", "Đăng nhập"), ("Sign in", "Đăng nhập"),
        ("Sign up", "Đăng ký"), ("Register", "Đăng ký"), ("Create account", "Tạo tài khoản"),
        ("Forgot password?", "Quên mật khẩu?"), ("Password", "Mật khẩu"), ("Username", "Tên người dùng"), ("Remember me", "Ghi nhớ đăng nhập"),
        ("Save", "Lưu"), ("Save as", "Lưu thành"), ("Save changes", "Lưu thay đổi"), ("Cancel", "Hủy"), ("Discard", "Hủy bỏ"),
        ("Dismiss", "Bỏ qua"), ("Skip", "Bỏ qua"), ("Ignore", "Bỏ qua"), ("Close", "Đóng"), ("Open", "Mở"),
        ("Delete", "Xóa"), ("Remove", "Gỡ bỏ"), ("Clear", "Xóa hết"), ("Edit", "Chỉnh sửa"), ("Undo", "Hoàn tác"), ("Redo", "Làm lại"),
        ("Copy", "Sao chép"), ("Paste", "Dán"), ("Cut", "Cắt"), ("Select all", "Chọn tất cả"),
        ("Submit", "Gửi"), ("Send", "Gửi"), ("Apply", "Áp dụng"), ("Confirm", "Xác nhận"), ("Continue", "Tiếp tục"),
        ("Next", "Tiếp theo"), ("Previous", "Trước"), ("Back", "Quay lại"), ("Done", "Xong"), ("Finish", "Hoàn tất"),
        ("Retry", "Thử lại"), ("Try again", "Thử lại"), ("Refresh", "Làm mới"), ("Reload", "Tải lại"), ("Reset", "Đặt lại"),
        ("Search", "Tìm kiếm"), ("Filter", "Bộ lọc"), ("Sort by", "Sắp xếp theo"), ("View all", "Xem tất cả"), ("See more", "Xem thêm"),
        ("Show more", "Hiển thị thêm"), ("Learn more", "Tìm hiểu thêm"), ("Read more", "Đọc thêm"),
        ("Dashboard", "Bảng điều khiển"), ("Home", "Trang chủ"), ("Settings", "Cài đặt"), ("Preferences", "Tùy chọn"),
        ("Profile", "Hồ sơ"), ("Account", "Tài khoản"), ("Notifications", "Thông báo"), ("Messages", "Tin nhắn"), ("Help", "Trợ giúp"),
        ("Support", "Hỗ trợ"), ("About", "Giới thiệu"), ("Contact us", "Liên hệ"), ("Privacy policy", "Chính sách quyền riêng tư"),
        ("Terms of service", "Điều khoản dịch vụ"), ("Feedback", "Phản hồi"), ("Language", "Ngôn ngữ"), ("Overview", "Tổng quan"),
        ("Download", "Tải xuống"), ("Upload", "Tải lên"), ("Install", "Cài đặt ứng dụng"), ("Update", "Cập nhật"), ("Upgrade", "Nâng cấp"),
        ("Share", "Chia sẻ"), ("Follow", "Theo dõi"), ("Unfollow", "Bỏ theo dõi"), ("Like", "Thích"), ("Comment", "Bình luận"), ("Reply", "Trả lời"),
        ("Check out", "Thanh toán"), ("Checkout", "Thanh toán"), ("Add to cart", "Thêm vào giỏ hàng"), ("Cart", "Giỏ hàng"),
        ("Buy now", "Mua ngay"), ("Order", "Đơn hàng"), ("Orders", "Đơn hàng"), ("Out of stock", "Hết hàng"), ("In stock", "Còn hàng"),
        ("Cash on delivery", "Thanh toán khi nhận hàng"), ("Shipping", "Vận chuyển"), ("Billing", "Thanh toán hóa đơn"),
        ("Subscription", "Gói đăng ký"), ("Free trial", "Dùng thử miễn phí"), ("Invoice", "Hóa đơn"),
        ("Enable", "Bật"), ("Disable", "Tắt"), ("Enabled", "Đã bật"), ("Disabled", "Đã tắt"), ("Loading", "Đang tải"), ("Pending", "Đang chờ xử lý"),
        ("Approved", "Đã duyệt"), ("Rejected", "Bị từ chối"), ("Completed", "Đã hoàn thành"), ("Failed", "Thất bại"), ("Draft", "Bản nháp"),
        ("File", "Tệp"), ("Folder", "Thư mục"), ("Print", "In"), ("Rename", "Đổi tên"), ("Quit", "Thoát"), ("Exit", "Thoát"),
    ]
}
