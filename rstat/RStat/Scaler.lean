import Data.Scaler

/-! # RStat.Scaler：相容別名

縮放器本體已遷入 `Data.Scaler`（資料相關程式集中 `data/`）；
此處保留 `RStat.StandardScaler` / `RStat.MinMaxScaler` 名稱供既有程式使用。 -/

namespace RStat

abbrev StandardScaler := Data.StandardScaler
abbrev MinMaxScaler := Data.MinMaxScaler

namespace StandardScaler
def fit := Data.StandardScaler.fit
def transform := Data.StandardScaler.transform
def fitTransform := Data.StandardScaler.fitTransform
end StandardScaler

namespace MinMaxScaler
def fit := Data.MinMaxScaler.fit
def transform := Data.MinMaxScaler.transform
def fitTransform := Data.MinMaxScaler.fitTransform
end MinMaxScaler

end RStat
