;;;; marzv1one-question.asd --- a cell the organism made, its definitions one per file. Generated at each definition; edit freely, the component list is the load order.

(defsystem "marzv1one-question"
  :description
  "Ask the operator a question with a GUI dialog on their own screen: the question tool the model calls, and /question to drive it by hand"
  :class
  nodecode.kernel:layer
  :depends-on
  ("nodecode")
  :serial
  t
  :components
  ((:file "cell") (:file "question")))
