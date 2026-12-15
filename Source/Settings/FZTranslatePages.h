// The lyrics translation settings' own pages: the language list (searchable), the translator choice (Apple's greyed
// out below iOS 18) and the offline translator's languages.
#pragma once
#import <UIKit/UIKit.h>

UIViewController *FZTranslateIntoPage(void);
UIViewController *FZTranslatorPage(void);
UIViewController *FZOfflineLanguagesPage(void);
NSString *FZTranslatorName(void);
