#pragma once
#import <Foundation/Foundation.h>
#include <stdint.h>

// Single source of truth for human-readable Cartoon Wars 3 mode and branch names.
// Verified against Q:\CW3_dump\extracted\Payload\CW3.app\CW3.i64.

static inline NSString *CW3ModeDisplayName(int32_t battleMode) {
    switch (battleMode) {
        case 0:   return @"Chưa Vào Trận / Đang Tải";
        case 3:   return @"Thám Hiểm (Adventure)";
        case 21:  return @"Sảnh Chính (Lobby)";
        case 22:  return @"Đột Kích PvP (Raid)";
        case 23:  return @"Công Thành — Đá Xanh (Siege)";
        case 24:  return @"Đấu Đội (Team Battle)";
        case 33:  return @"Chiến Dịch Xạ Thủ (Gunner)";
        case 39:  return @"Xạ Thủ Đột Kích (Gunner Raid)";
        case 41:  return @"Đấu Trường Xạ Thủ (Gunner VS)";
        case 68:  return @"Cướp Bóc Tài Nguyên (Plunder)";
        case 104: return @"Săn Boss Đội (Team Raid)";
        case 106: return @"Thử Thách Hàng Ngày (Daily Challenge)";
        case 131: return @"Tháp Vô Tận — Tầng Xạ Thủ (Tower Gunner)";
        case 132: return @"Tháp Vô Tận — Tầng Quân Đoàn (Tower Army)";
        default:  return [NSString stringWithFormat:@"Chế Độ Khác (#%d)", battleMode];
    }
}

static inline NSString *CW3ModeShortName(int32_t battleMode) {
    switch (battleMode) {
        case 0:   return @"Chờ";
        case 3:   return @"Thám Hiểm";
        case 21:  return @"Sảnh";
        case 22:  return @"Raid";
        case 23:  return @"Siege (Đá Xanh)";
        case 24:  return @"Team Battle";
        case 33:  return @"Xạ Thủ";
        case 39:  return @"Xạ Thủ Đột Kích";
        case 41:  return @"Đấu Trường Xạ Thủ";
        case 68:  return @"Cướp Bóc";
        case 104: return @"Săn Boss Đội";
        case 106: return @"Thử Thách Ngày";
        case 131: return @"Tháp (Xạ Thủ)";
        case 132: return @"Tháp (Quân Đoàn)";
        default:  return @"Khác";
    }
}

static inline NSString *CW3AdventureSlot6BranchName(NSInteger idx) {
    switch (idx) {
        case 0:  return @"Mặc Định (Nhánh Chính)";
        case 1:  return @"Nhánh Phụ 1 (Kiểm Tra Màn 1)";
        case 2:  return @"Nhánh Phụ 2 (Kiểm Tra Màn 2)";
        default: return @"Không Xác Định";
    }
}
