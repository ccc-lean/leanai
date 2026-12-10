import PExpert.ProbDSL

-- 例一：noisy-OR 因果模型（自動展開成 CPT）
probexpert Medical where
  prior flu 1/10
  prior covid 1/20
  causes flu -> fever 4/5
  causes covid -> fever 3/4
  leak fever 1/50
  causes fever -> cough 2/3
  causes flu -> fatigue 1/2
  leak cough 1/20
  evidence cough yes
end

#prob Medical flu
#post Medical
#verify Medical

-- 例二：經典警報網路（任意 CPT，多父節點）
probexpert Alarm where
  prior burglary 1/1000
  prior earthquake 1/500
  cpt alarm given burglary yes, earthquake yes : 95/100
  cpt alarm given burglary yes, earthquake no : 94/100
  cpt alarm given burglary no, earthquake yes : 29/100
  cpt alarm given burglary no, earthquake no : 1/1000
  cpt john given alarm yes : 90/100
  cpt john given alarm no : 5/100
  cpt mary given alarm yes : 70/100
  cpt mary given alarm no : 1/100
  evidence john yes
  evidence mary yes
end

#prob Alarm burglary
#verify Alarm
