import Testing
@testable import EzTranslateCore

@Test(arguments: [
    "Xin chào, bạn có khỏe không?", "Lưu", "Hủy", "ĐĂNG NHẬP", "Cài đặt",
    "Vui lòng mở file config trước khi deploy lên server",
    "Hôm nay toi khong di lam vi troi mua",
    "toi khong biet lam the nao de sua loi nay",
    "Tie\u{302}\u{301}ng Vie\u{323}\u{302}t",
])
func detectsVietnamese(_ text: String) {
    #expect(Direction.detect(text) == .vietnameseToEnglish)
}

@Test(arguments: [
    "Hello, how are you?", "Save", "Cancel", "Settings", "OK", "", "12345 !!",
    "Nguyễn Văn An is our new engineering manager, starting Monday",
    "We met at the café to discuss the project",
])
func detectsEnglish(_ text: String) {
    #expect(Direction.detect(text) == .englishToVietnamese)
}
