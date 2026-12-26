;; ======================================================================
;; Schweissnaht V3_010 - Kehl- und V-Naehte fuer Creo Elements/Direct Modeling
;;
;; Bedienung: Nahtdicke a eingeben, Grundflaeche waehlen, eine oder mehrere
;; Flaechen waehlen, die mit der Grundflaeche verschweisst werden. Fertig.
;;
;; Ablauf:
;;   1. Nahtverlauf suchen: Kanten der einen Flaeche, die an der anderen
;;      liegen (auch mit kleinem Spalt). Gibt es keine Kante, wird die
;;      Schnittkurve der beiden Flaechen verwendet.
;;   2. Entlang des Verlaufs Dreiecksprofile bilden: Wurzel, Schenkel auf
;;      der Grundflaeche, Schenkel auf der anderen Flaeche.
;;   3. Nahtstuecke, deren Enden sich treffen, verbinden. Aussenecken werden
;;      als Kreisbogen um die Ecke gefuehrt, Innenecken auf Gehrung.
;;   4. Koerper erzeugen, vereinigen und in der gemeinsamen Baugruppe in die
;;      Unterbaugruppe SN legen. SN entsteht mit der ersten Naht.
;;
;; Liegt eine Flaeche parallel neben der Grundflaeche (buendiger Stoss), entsteht
;; statt der Kehlnaht eine V-Naht entlang der Fuge.
;;
;; Liegt eine Rundung an einer Flaeche an, fuellt die Naht den Spalt daneben. An
;; Gehrungen entsteht aussen eine Ecknaht.
;;
;; "Ganze Baugruppe" schweisst ohne weitere Auswahl alle Bauteile einer Baugruppe,
;; die sich beruehren.
;;
;; Auf Wunsch wird die Naht unterbrochen: Nahtstuecke gleicher Laenge mit Abstand,
;; an jedem Ende und an jeder Ecke liegt eine Naht.
;;
;; Bei mehreren Flaechen wird der Nahtzug auf Wunsch geschlossen: fehlende Flaechen
;; werden ergaenzt, ueberstehende Stuecke entfernt.
;;
;; "Realistische Darstellung" praegt Raupen in die Sichtflaeche der Naht. "Fase
;; erstellen" zieht bei V-Naehten die Nut von den Blechen ab.
;;
;; Zweiter Dialog (nur in Annotation): einheitliche Schraffur fuer alle Naehte.
;;
;; Grundsatz: lieber eine Naht mit Hinweis als gar keine Naht.
;; Dateikodierung: nur ASCII-Zeichen verwenden.
;; ======================================================================

(in-package :oli)
(use-package :oli)

(defvar *kn-notes* nil)        ; Hinweise fuer die Abschlussmeldung
(defvar *kn-why* nil)          ; haeufigster Grund, wenn kein Verlauf gefunden wird
(defvar *kn-a* 3.0d0)          ; Nahtdicke
(defvar *kn-max-gap* 1.0d0)    ; groesster ueberbrueckter Spalt (Dialog)
(defvar *kn-max-step* 1.0d0)   ; groesster Hoehenversatz paralleler Flaechen (Dialog)
(defvar *kn-reach* nil)        ; Spalt an beiden Flaechen zulassen
(defvar *kn-wide* nil)         ; Spalt war stellenweise knapp zu gross
(defvar *kn-loose* 0)          ; Stellen, die nur mit *KN-REACH* passen
(defvar *kn-error* nil)        ; letzte Fehlermeldung von Creo
(defvar *kn-parts* nil)        ; Pfade aller beteiligten Bauteile
(defvar *kn-piece* nil)        ; Laenge der Nahtstuecke, NIL = durchgehende Naht
(defvar *kn-space* 50.0d0)     ; Abstand zwischen den Nahtstuecken
(defvar *kn-spaces* nil)       ; tatsaechlich verwendete Abstaende
(defvar *kn-close* nil)        ; Nahtzug schliessen
(defvar *kn-tees* nil)         ; Stellen, an denen eine Naht geteilt wurde
(defvar *kn-far* nil)          ; groessere Luecke, die an einer Ecke ueberbrueckt wird
(defvar *kn-bead* nil)         ; Raupen darstellen
(defvar *kn-bevel* nil)        ; Bleche bei V-Naehten anfasen
(defvar *kn-raise* nil)        ; V-Naht hoeher als das Blech: Mass, :BEAD oder NIL
(defvar *kn-cache* nil)        ; Kanten je Flaeche: (Flaeche Kanten0 Kanten1), Kante = (Kurve Quader)
(defvar *kn-memo* nil)         ; Punkte je Nahtstueck, nur waehrend der Automatik
(defvar *kn-zone* nil)         ; nur Kanten in diesem Quader zaehlen
(defvar *kn-show* t)           ; Protokoll und Hinweise nach dem Ausfuehren anzeigen

;; Pruefpunkte liegen etwas neben der Kante, weil Creo auf dem Flaechenrand
;; nicht zuverlaessig "liegt auf der Flaeche" meldet.
(defparameter *kn-eps* 0.05d0)
(defparameter *kn-on-tol* 0.03d0)
;; Zulaessiger Winkel zwischen den Bauteilen (Oeffnungswinkel der Naht).
(defparameter *kn-min-angle* 25.0d0)
(defparameter *kn-max-angle* 155.0d0)
;; Bei stumpfen Winkeln waechst der Schenkel nicht ueber dieses Vielfache von a.
(defparameter *kn-max-leg* 2.5d0)

;; Protokollzeile, abschaltbar im Dialog
(defun kn-log (text)
  (when *kn-show* (display text))
  nil)

(defun kn-note (text)
  (pushnew text *kn-notes* :test #'equal)
  nil)

;; ----------------------------------------------------------------------
;; Vektoren
;; ----------------------------------------------------------------------
(defun kn-vec (x y z) (make-gpnt3d :x x :y y :z z))
(defun kn-add (a b)
  (kn-vec (+ (gpnt3d_x a) (gpnt3d_x b)) (+ (gpnt3d_y a) (gpnt3d_y b)) (+ (gpnt3d_z a) (gpnt3d_z b))))
(defun kn-sub (a b)
  (kn-vec (- (gpnt3d_x a) (gpnt3d_x b)) (- (gpnt3d_y a) (gpnt3d_y b)) (- (gpnt3d_z a) (gpnt3d_z b))))
(defun kn-mul (a f)
  (kn-vec (* (gpnt3d_x a) f) (* (gpnt3d_y a) f) (* (gpnt3d_z a) f)))
(defun kn-dot (a b)
  (+ (* (gpnt3d_x a) (gpnt3d_x b)) (* (gpnt3d_y a) (gpnt3d_y b)) (* (gpnt3d_z a) (gpnt3d_z b))))
(defun kn-cross (a b) (sd-vec-cross-product a b))
(defun kn-len (a) (sqrt (kn-dot a a)))
(defun kn-dist (a b) (kn-len (kn-sub a b)))
(defun kn-unit (a)
  (let ((l (kn-len a))) (when (> l 1.0d-9) (kn-mul a (/ 1.0d0 l)))))
;; Punkt P + F * Richtung
(defun kn-go (p dir f) (kn-add p (kn-mul dir f)))
(defun kn-mix (a b f) (kn-go a (kn-sub b a) f))
(defun kn-angle (a b)
  (acos (max -1.0d0 (min 1.0d0 (kn-dot a b)))))
(defun kn-deg (x) (* x (/ 180.0d0 pi)))
(defun kn-rad (x) (* x (/ pi 180.0d0)))
;; Anteil von A quer zur Einheitsrichtung N
(defun kn-across (a n) (kn-go a n (- (kn-dot a n))))
;; Vorzeichenbehafteter Winkel von A nach B um die Achse
(defun kn-turn-angle (a b axis)
  (atan (kn-dot (kn-cross a b) axis) (kn-dot a b)))

;; ----------------------------------------------------------------------
;; Flaechen: (SEL_ITEM Teilepfad Art Punkt Richtung Radius Teilflaechen)
;; Art: :plane (Punkt, Normale), :cylinder (Achspunkt, Achse, Radius), :other
;; ----------------------------------------------------------------------
(defun kn-face-data (sel)
  (let ((g (sd-inq-geo-props sel :dest-space :global)) (path (sd-inq-obj-pathname sel)))
    (cond
      ((and g (sd-plane-p g))
       (list sel path :plane (sd-plane-origin g) (kn-unit (sd-plane-normal g)) nil))
      ((and g (sd-cylinder-p g))
       (list sel path :cylinder (sd-cylinder-center g) (kn-unit (sd-cylinder-axis-dir g))
             (sd-cylinder-radius g)))
      (t (list sel path :other nil nil nil)))))
(defun kn-plane-p (face) (eq (third face) :plane))
(defun kn-cylinder-p (face) (eq (third face) :cylinder))

(defun kn-same-surface-p (a b)
  (and (equal (second a) (second b)) (eq (third a) (third b))
       (cond
         ((kn-plane-p a)
          (and (> (kn-dot (fifth a) (fifth b)) 0.9999999d0)
               (< (abs (kn-dot (kn-sub (fourth b) (fourth a)) (fifth a))) 0.001d0)))
         ((kn-cylinder-p a)
          (and (< (abs (- (sixth a) (sixth b))) 0.001d0)
               (> (abs (kn-dot (fifth a) (fifth b))) 0.9999999d0)
               (< (kn-len (kn-across (kn-sub (fourth b) (fourth a)) (fifth a))) 0.001d0)))
         (t nil))))

(defun kn-select (path kind)
  (let ((part (sd-pathname-to-obj path)))
    (and part (sd-call-cmds (get_selection :focus_type kind :no_highlight :select :selected_part part :all_3d)
                            :failure nil))))

;; Ein Rohr besteht oft aus zwei halben Zylinderflaechen, und eine Platte kann
;; geteilt sein. Alle Teilflaechen derselben Flaeche zaehlen zusammen.
(defun kn-face (sel with-planes)
  (let* ((face (kn-face-data sel)) (sels (list sel)))
    (when (or (kn-cylinder-p face) (and with-planes (kn-plane-p face)))
      (dolist (s (kn-select (second face) (if (kn-plane-p face) *sd-plane-seltype* *sd-cylinder-seltype*)))
        (when (kn-same-surface-p face (kn-face-data s)) (push s sels))))
    (append face (list (reverse sels)))))

;; Naechster Punkt und Aussennormale auf der unbegrenzt gedachten Flaeche.
(defun kn-foot (face p)
  (if (kn-plane-p face)
      (let ((n (fifth face)))
        (list (kn-go p n (- (kn-dot (kn-sub p (fourth face)) n))) n))
    (let* ((sel (first face))
           (pr (sd-proj-pnt-on-face sel p :source-space :global :sf-space t))
           (d (and pr (sd-inq-face-pnt sel :u (sd-face-relax-pnt-u pr) :v (sd-face-relax-pnt-v pr)
                                       :coordinates t :normal t :dest-space :global :sf-space t)))
           (n (and d (getf d :normal) (kn-unit (getf d :normal)))))
      (when n (list (getf d :coordinates) n)))))

;; Liegt P auf der begrenzten Flaeche?
(defun kn-on-face-p (face p tol)
  (some (lambda (sel)
          (let ((pr (sd-proj-pnt-on-face sel p :source-space :global :sf-space nil)))
            (and pr (<= (abs (sd-face-relax-pnt-dist pr)) tol))))
        (nth 6 face)))

;; Liegt P im Inneren des Bauteils? Ein Strahl trifft von innen eine ungerade
;; Anzahl Flaechen. Bei Widerspruch entscheidet ein dritter Strahl.
(defun kn-inside-p (path p)
  (let ((part (sd-pathname-to-obj path)))
    (labels ((kn-odd (x y z)
               (oddp (length (sd-get-faces-along-ray part p (kn-unit (kn-vec x y z))
                                                     :include-details t :in-dir-only t)))))
      (when part
        (let ((a (kn-odd 0.37d0 0.61d0 0.70d0)) (b (kn-odd -0.53d0 0.29d0 0.79d0)))
          (if (eq a b) a (kn-odd 0.21d0 -0.83d0 0.51d0)))))))

;; Laeuft die Naht hier durch ein anderes gewaehltes Bauteil?
(defun kn-blocked-p (s f0 f1)
  (and (fboundp 'sd-get-faces-along-ray)
       (some (lambda (path)
               (and (not (equal path (second f0))) (not (equal path (second f1)))
                    (kn-inside-p path (kn-go (kn-go (kn-root s) (kn-r0 s) 0.1d0) (kn-r1 s) 0.1d0))))
             *kn-parts*)))

;; ----------------------------------------------------------------------
;; Nahtquerschnitt an einer Stelle:
;; (Wurzel Normale0 Normale1 Nahtrichtung Schenkel0 Schenkel1 Winkel Spalt)
;; Index 0 = Grundflaeche, 1 = andere Flaeche. Die Nahtrichtung n0 x n1 laeuft
;; bei allen Flaechen gleichsinnig um das Bauteil.
;; ----------------------------------------------------------------------
(defun kn-root (s) (nth 0 s))
(defun kn-n0 (s) (nth 1 s))
(defun kn-n1 (s) (nth 2 s))
(defun kn-t (s) (nth 3 s))
(defun kn-r0 (s) (nth 4 s))
(defun kn-r1 (s) (nth 5 s))
(defun kn-alpha (s) (nth 6 s))
(defun kn-gap (s) (nth 7 s))

(defun kn-section (p f0 f1)
  (let ((q p) (a nil) (b nil))
    ;; Wurzel = Schnitt beider Flaechen in der Naehe von P. Bei einem Spalt
    ;; liegt sie auf der gedachten Verlaengerung.
    (dotimes (i 15)
      (setq a (kn-foot f0 q) b (kn-foot f1 q))
      (unless (and a b) (return-from kn-section nil))
      (let* ((n0 (second a)) (n1 (second b)) (c (kn-dot n0 n1)) (det (- 1.0d0 (* c c)))
             (d0 (kn-dot (kn-sub (first a) q) n0)) (d1 (kn-dot (kn-sub (first b) q) n1)))
        (when (< det 0.03d0) (setq *kn-why* (or *kn-why* :angle)) (return-from kn-section nil))
        (when (< (+ (abs d0) (abs d1)) 1.0d-8) (return nil))
        (setq q (kn-go (kn-go q n0 (/ (- d0 (* c d1)) det)) n1 (/ (- d1 (* c d0)) det)))))
    (let* ((n0 (second a)) (n1 (second b)) (dir (kn-unit (kn-cross n0 n1)))
           (r0 (kn-unit (kn-cross dir n0))) (r1 (kn-unit (kn-cross n1 dir)))
           (alpha (kn-angle r0 r1)))
      (list q n0 n1 dir r0 r1 alpha (* (kn-dist p q) (sin alpha))))))

;; Beginnt FACE neben P in einem Abstand, der entlang der Naht (AXIS) etwa gleich
;; bleibt? Eine schraeg abgeschnittene Flaeche ist kein Spalt.
(defun kn-even-lead-p (face p dir axis)
  (let ((lead (kn-lead face p dir *kn-on-tol*)))
    (and lead
         (or (= lead 0.0d0)
             (some (lambda (x)
                     (let ((l (kn-lead face (kn-go p axis x) dir *kn-on-tol*)))
                       (and l (< (abs (- l lead)) 0.2d0))))
                   '(1.0d0 -1.0d0))))))

;; Gehen beide Flaechen von der Wurzel weg weiter? Stossen zwei Bleche nur mit
;; den Ecken aneinander, beginnen beide erst ein Stueck neben der Wurzel.
(defun kn-begins-p (s p side f0 f1)
  (let ((p0 (if (eq side :on0) p (kn-root s))) (p1 (if (eq side :on1) p (kn-root s))))
    (cond
      ((and (kn-on-face-p f0 (kn-go p0 (kn-r0 s) *kn-eps*) *kn-on-tol*)
            (kn-on-face-p f1 (kn-go p1 (kn-r1 s) *kn-eps*) *kn-on-tol*)) t)
      ((and (kn-even-lead-p f0 p0 (kn-r0 s) (kn-t s)) (kn-even-lead-p f1 p1 (kn-r1 s) (kn-t s)))
       (incf *kn-loose*) *kn-reach*)
      (t nil))))

;; Kurve = (Funktion Laenge Lage). Die Funktion liefert fuer F = 0..1
;; (Punkt Tangente); Lage = :on0, :on1 (Kante welcher Flaeche) oder :both.
;; Ein vierter Wert (Funktion von F und Pruefstelle) ersetzt die Pruefung unten.
(defun kn-valid (curve f f0 f1)
  (when (fourth curve) (return-from kn-valid (funcall (fourth curve) f f)))
  (when (kn-beside-p f0 f1) (return-from kn-valid (kn-beside-section curve f f f0 f1)))
  (let* ((e (funcall (first curve) f)) (p (first e)) (side (third curve))
         (s (and p (kn-section p f0 f1))))
    (when s
      (cond
        ((> (kn-gap s) *kn-max-gap*)
         ;; Knapp zu grosser Spalt: fuer den Hinweis merken.
         (when (and (< (kn-gap s) (+ 2.0d0 *kn-max-gap*)) (second e) (> (abs (kn-dot (second e) (kn-t s))) 0.9d0)
                    ;; Kanten hinter der Flaeche (durchgestecktes Teil) zaehlen nicht.
                    (> (kn-dot (kn-sub p (kn-root s)) (kn-add (kn-r0 s) (kn-r1 s))) 0.0d0)
                    (kn-begins-p s p side f0 f1))
           (setq *kn-wide* t))
         nil)
        ((not (and (second e) (> (abs (kn-dot (second e) (kn-t s))) 0.9d0))) nil)
        ;; Beide Flaechen muessen von der Wurzel weg weitergehen.
        ((not (kn-begins-p s p side f0 f1)) nil)
        ((not (<= *kn-min-angle* (kn-deg (kn-alpha s)) *kn-max-angle*)) (setq *kn-why* :flat) nil)
        ;; Der Schenkel muss ueber den Spalt hinausreichen.
        ((> (kn-gap s) (* 0.85d0 (kn-leg s *kn-a*) (sin (kn-alpha s)))) (setq *kn-why* (or *kn-why* :small)) nil)
        ((kn-blocked-p s f0 f1) nil)
        (t s)))))

;; Gueltige Abschnitte (Fa Fb) einer Kurve; Grenzen durch Halbieren verfeinert.
(defun kn-ranges (curve f0 f1)
  (let* ((len (second curve)) (n (max 24 (min 160 (ceiling (/ len 5.0d0)))))
         (edge (min 0.004d0 (/ 0.03d0 len))) (snap (/ 0.3d0 len))
         (last nil) (last-ok nil) (from nil) (out nil))
    (labels ((kn-ok-at (f)
               (if (and (or (null *kn-zone*) (let ((p (first (funcall (first curve) f)))) (and p (kn-boxes-meet-p *kn-zone* (list p p)))))
                        (kn-valid curve f f0 f1)) t nil))
             (kn-limit (good bad)
               (dotimes (i 14) (let ((m (/ (+ good bad) 2.0d0))) (if (kn-ok-at m) (setq good m) (setq bad m))))
               good)
             (kn-finish (to)
               (let ((a (if (< from snap) 0.0d0 from)) (b (if (> to (- 1.0d0 snap)) 1.0d0 to)))
                 (when (> (* (- b a) len) 0.5d0) (push (list a b) out)))
               (setq from nil)))
      (dotimes (i (1+ n))
        (let* ((f (max edge (min (- 1.0d0 edge) (/ i (* 1.0d0 n))))) (good (kn-ok-at f)))
          (cond
            ((and good (not last-ok)) (setq from (if last (kn-limit f last) f)))
            ((and last-ok (not good)) (kn-finish (kn-limit last f))))
          (setq last f last-ok good)))
      (when last-ok (kn-finish last)))
    (reverse out)))

;; ----------------------------------------------------------------------
;; Kurven: Bauteilkanten und Schnittkurven
;; ----------------------------------------------------------------------
(defun kn-curve-length (fn)
  (let ((sum 0.0d0) (p (first (funcall fn 0.0d0))))
    (dotimes (i 16)
      (let ((q (first (funcall fn (/ (1+ i) 16.0d0)))))
        (when (and p q) (incf sum (kn-dist p q)))
        (setq p q)))
    sum))

;; Kurve einer Kante, wenn sie auf der Flaeche liegt. Der Rand der Flaeche wird
;; spaeter in KN-VALID geprueft.
(defun kn-edge-curve (edge face side)
  (let* ((g (sd-inq-edge-geo edge :dest-space :global))
         (s0 (and g (sd-edge-s-start g))) (s1 (and g (sd-edge-s-end g))))
    (when (and (numberp s0) (numberp s1))
      (let* ((fn (lambda (f)
                   (let ((d (sd-inq-edge-pnt edge :s (+ s0 (* f (- s1 s0))) :coordinates t :tangent t
                                             :dest-space :global)))
                     (when d
                       (list (getf d :coordinates) (and (getf d :tangent) (kn-unit (getf d :tangent)))))))))
        (when (every (lambda (f)
                       (let* ((p (first (funcall fn f))) (q (and p (kn-foot face p))))
                         (and q (< (kn-dist p (first q)) 0.01d0))))
                     '(0.13d0 0.5d0 0.87d0))
          (let ((len (kn-curve-length fn)))
            (when (> len 0.5d0) (list fn len side))))))))

(defun kn-face-edges (face side)
  (let* ((row (assoc face *kn-cache* :test #'eq)) (nr (if (eq side :on0) 1 2)))
    (if (and row (nth nr row))
        (mapcar #'first (remove-if-not (lambda (e) (or (null *kn-zone*) (kn-boxes-meet-p (second e) *kn-zone*))) (nth nr row)))
      (let ((edges (remove-if #'null (mapcar (lambda (edge) (kn-edge-curve edge face side))
                                             (kn-select (second face) *sd-edge-3d-seltype*)))))
        (if (null row) edges
          (progn (setf (nth nr row) (mapcar (lambda (e) (list e (kn-curve-box e))) edges))
                 (if edges (kn-face-edges face side) nil)))))))

;; Kanten ohne Beschraenkung auf *KN-ZONE*; KNOWN = schon bekannte Kanten
(defun kn-all-edges (face side known)
  (if (or *kn-cache* (null known)) (let ((*kn-zone* nil)) (kn-face-edges face side)) known))

;; Tangente numerisch, Punkt aus einer Parameterfunktion.
(defun kn-numeric-curve (point)
  (let* ((fn (lambda (f)
               (let ((a (funcall point (- f 1.0d-4))) (p (funcall point f)) (b (funcall point (+ f 1.0d-4))))
                 (when (and a p b) (list p (kn-unit (kn-sub b a)))))))
         (len (kn-curve-length fn)))
    (when (> len 0.5d0) (list fn len :both))))

;; Mantellinien des Zylinders CYL mit der Flaeche OTHER schneiden.
(defun kn-ruling-curve (cyl other branch)
  (let* ((c (fourth cyl)) (axis (fifth cyl)) (r (sixth cyl))
         (x (kn-unit (kn-across (if (< (abs (gpnt3d_x axis)) 0.9d0) (kn-vec 1.0d0 0.0d0 0.0d0)
                                  (kn-vec 0.0d0 1.0d0 0.0d0)) axis)))
         (y (kn-cross axis x)) (o (fourth other)) (u (fifth other)))
    (kn-numeric-curve
      (lambda (f)
        (let* ((w (* 2.0d0 pi f))
               (p (kn-add c (kn-add (kn-mul x (* r (cos w))) (kn-mul y (* r (sin w)))))))
          (if (kn-plane-p other)
              (let ((d (kn-dot axis u)))
                (when (> (abs d) 0.02d0) (kn-go p axis (/ (kn-dot (kn-sub o p) u) d))))
            ;; |quer(P + s*Achse - O)| = R
            (let* ((a (kn-across axis u)) (b (kn-across (kn-sub p o) u))
                   (qa (kn-dot a a)) (qb (kn-dot a b))
                   (qc (- (kn-dot b b) (* (sixth other) (sixth other)))))
              (when (> qa 0.001d0)
                (let ((disc (- (* qb qb) (* qa qc))))
                  (when (>= disc 0.0d0)
                    (kn-go p axis (/ (+ (- qb) (* branch (sqrt disc))) qa))))))))))))

(defun kn-plane-plane-curve (f0 f1 edges)
  (let* ((n0 (fifth f0)) (n1 (fifth f1)) (dir (kn-unit (kn-cross n0 n1)))
         (s (and dir (kn-section (fourth f1) f0 f1))) (o (and s (kn-root s))) (lo nil) (hi nil))
    (when o
      (dolist (e edges)
        (dolist (f '(0.0d0 0.25d0 0.5d0 0.75d0 1.0d0))
          (let ((w (kn-dot (kn-sub (first (funcall (first e) f)) o) dir)))
            (setq lo (if lo (min lo w) w) hi (if hi (max hi w) w)))))
      (when (and lo (> (- hi lo) 0.5d0))
        (kn-numeric-curve (lambda (f) (kn-go o dir (+ lo (* f (- hi lo))))))))))

(defun kn-intersection-curves (f0 f1 edges1)
  (remove-if #'null
    (cond
      ((and (kn-plane-p f0) (kn-plane-p f1)) (list (kn-plane-plane-curve f0 f1 edges1)))
      ((and (kn-cylinder-p f1) (kn-plane-p f0)) (list (kn-ruling-curve f1 f0 1.0d0)))
      ((and (kn-cylinder-p f0) (kn-plane-p f1)) (list (kn-ruling-curve f0 f1 1.0d0)))
      ((and (kn-cylinder-p f0) (kn-cylinder-p f1))
       ;; Immer vom duenneren Rohr aus, damit die Kurve geschlossen ist.
       (let* ((swap (< (sixth f0) (sixth f1))) (a (if swap f0 f1)) (b (if swap f1 f0)))
         (list (kn-ruling-curve a b 1.0d0) (kn-ruling-curve a b -1.0d0))))
      (t nil))))

;; ----------------------------------------------------------------------
;; Nahtstuecke: (Art Querschnitte Flaeche Bogen Erzeuger Laenge)
;; Art: :line (Anfang, Ende), :arc (Anfang, Ende; Bogen = Mitte Achse Winkel),
;;      :free (viele Querschnitte)
;; ----------------------------------------------------------------------
(defun kn-kind (seg) (nth 0 seg))
(defun kn-sections (seg) (nth 1 seg))
(defun kn-seg-face (seg) (nth 2 seg))
(defun kn-arc (seg) (nth 3 seg))
(defun kn-start (seg) (first (kn-sections seg)))
(defun kn-end (seg) (first (last (kn-sections seg))))

(defun kn-same-dir-p (a b) (> (kn-dot a b) 0.9999995d0))

(defun kn-line-p (secs)
  (let* ((a (first secs)) (b (first (last secs))) (dir (kn-unit (kn-sub (kn-root b) (kn-root a)))))
    (and dir
         (every (lambda (s)
                  (and (< (kn-len (kn-across (kn-sub (kn-root s) (kn-root a)) dir)) 0.01d0)
                       (kn-same-dir-p (kn-n0 s) (kn-n0 a)) (kn-same-dir-p (kn-n1 s) (kn-n1 a))))
                secs))))

;; Kreisbogen, wenn sich der ganze Querschnitt starr um eine Achse dreht.
(defun kn-find-arc (secs)
  (let* ((n (length secs)) (p0 (kn-root (first secs))) (p1 (kn-root (nth (floor n 3) secs)))
         (p2 (kn-root (nth (floor (* 2 n) 3) secs)))
         (u (kn-sub p1 p0)) (v (kn-sub p2 p0)) (w (kn-cross u v)) (ww (kn-dot w w)))
    (when (> ww 1.0d-9)
      (let* ((center (kn-add p0 (kn-mul (kn-add (kn-mul (kn-cross w u) (kn-dot v v))
                                                (kn-mul (kn-cross v w) (kn-dot u u)))
                                        (/ 1.0d0 (* 2.0d0 ww)))))
             (axis (kn-unit w)) (r (kn-dist center p0)) (angle 0.0d0) (prev nil) (ok (< r 100000.0d0))
             (ref nil))
        (when (< (kn-dot (kn-cross (kn-sub p0 center) (kn-t (first secs))) axis) 0.0d0)
          (setq axis (kn-mul axis -1.0d0)))
        (dolist (s secs)
          (let* ((d (kn-sub (kn-root s) center)) (rad (kn-unit (kn-across d axis))))
            (if (null rad) (setq ok nil)
              (let ((data (list (kn-len (kn-across d axis)) (kn-dot d axis)
                                (kn-dot (kn-n0 s) axis) (kn-dot (kn-n0 s) rad)
                                (kn-dot (kn-n1 s) axis) (kn-dot (kn-n1 s) rad))))
                (unless ref (setq ref data))
                (unless (and (every (lambda (x y tol) (< (abs (- x y)) tol)) data ref
                                    '(0.01d0 0.01d0 0.0005d0 0.0005d0 0.0005d0 0.0005d0))
                             (< (abs (kn-dot (kn-t s) rad)) 0.001d0)
                             (< (abs (kn-dot (kn-t s) axis)) 0.001d0))
                  (setq ok nil))
                (when prev (incf angle (kn-turn-angle prev rad axis)))
                (setq prev rad)))))
        (when (and ok (> angle 0.001d0)) (list center axis (min angle (* 2.0d0 pi))))))))

;; Anzahl der Querschnitte einer Raumkurve: hoechstens 10 Grad je Schritt und
;; rund 0.1 mm Sehnenabweichung.
(defun kn-free-count (secs len)
  (let ((turn 0.0d0) (a (first secs)))
    (dolist (b (cdr secs))
      (incf turn (max (kn-angle (kn-t a) (kn-t b)) (kn-angle (kn-n0 a) (kn-n0 b))
                      (kn-angle (kn-n1 a) (kn-n1 b))))
      (setq a b))
    (if (< turn 0.001d0) 6
      (let* ((r (/ len turn)) (delta (min (kn-rad 10.0d0) (* 2.0d0 (acos (max 0.5d0 (- 1.0d0 (/ 0.1d0 (max r 0.2d0)))))))))
        (max 6 (min 96 (ceiling (/ turn delta))))))))

(defun kn-segment (curve range f0 f1)
  (let* ((fa (first range)) (fb (second range)) (len (* (second curve) (- fb fa)))
         (beside (kn-beside-p f0 f1)) (rim (min (* 0.05d0 (- fb fa)) (/ (if (fourth curve) 0.35d0 0.1d0) (second curve))))
         (flip nil)
         ;; Mit U und V (0..1 in Nahtrichtung) nur ein Teil des Stuecks.
         (gen (lambda (n &optional (u 0.0d0) (v 1.0d0))
                (let* ((secs nil) (ga (if flip (- 1.0d0 v) u)) (gb (if flip (- 1.0d0 u) v)))
                  (dotimes (i (1+ n))
                    (let* ((f (+ fa (* (+ ga (* (/ i (* 1.0d0 n)) (- gb ga))) (- fb fa)))) (e (funcall (first curve) f))
                           (s (cond ((fourth curve) (funcall (fourth curve) f (max (+ fa rim) (min (- fb rim) f))))
                                    (beside (kn-beside-section curve f (max (+ fa rim) (min (- fb rim) f)) f0 f1))
                                    ((first e) (kn-section (first e) f0 f1)))))
                      (when s (push s secs))))
                  ;; Immer in Nahtrichtung sortieren.
                  (when (cdr secs)
                    (if (> (kn-dot (kn-sub (kn-root (first secs)) (kn-root (second secs))) (kn-t (first secs))) 0.0d0)
                        (reverse secs)
                      secs)))))
         (secs (funcall gen 18)))
    ;; Laeuft die Kante gegen die Nahtrichtung?
    (when secs
      (let ((e0 (first (funcall (first curve) fa))) (e1 (first (funcall (first curve) (+ fa (* 0.02d0 (- fb fa)))))))
        (when (and e0 e1 (< (kn-dot (kn-sub e1 e0) (kn-t (if (< (kn-dist e0 (kn-root (first secs))) (kn-dist e0 (kn-root (first (last secs)))))
                                                             (first secs) (first (last secs))))) 0.0d0))
          (setq flip t))))
    (when (and secs (> (length secs) 12))
      (if (kn-line-p secs)
          (list :line (list (first secs) (first (last secs))) f1 nil gen len)
        ;; Winzige Rundungen weglassen, die Nachbarstuecke treffen sich dort.
        (when (> len 1.0d0) (let ((arc (kn-find-arc secs)))
          (if arc (list :arc (list (first secs) (first (last secs))) f1 arc gen len)
            (list :free (funcall gen (kn-free-count secs len)) f1 nil gen len))))))))

;; Bogen in viele Querschnitte aufloesen, wenn er an einer Ecke schraeg endet.
(defun kn-as-free (seg)
  (if (eq (kn-kind seg) :arc)
      (let* ((gen (nth 4 seg)) (len (nth 5 seg)))
        (list :free (funcall gen (kn-free-count (funcall gen 18) len)) (kn-seg-face seg) nil gen len))
    seg))

;; Punkte der Wurzel entlang eines Nahtstuecks
(defun kn-roots (seg)
  (let ((row (assoc seg (cdr *kn-memo*) :test #'eq)))
    (if row (second row)
      (let ((points (mapcar #'kn-root (if (eq (kn-kind seg) :line) (kn-sections seg) (funcall (nth 4 seg) 60)))))
        (when *kn-memo* (setf (cdr *kn-memo*) (cons (list seg points) (cdr *kn-memo*))))
        points))))

(defun kn-covered-p (seg others &optional (tol 0.2d0))
  ;; Liegt die Mitte von SEG schon auf einem bekannten Nahtstueck?
  (let* ((secs (funcall (nth 4 seg) 2)) (m (and (cdr secs) (kn-root (second secs)))))
    (or (null m)
        (some (lambda (o)
                (let ((items (kn-roots o)) (hit nil))
                  (loop while (cdr items) do
                    (let* ((a (first items)) (b (second items)) (d (kn-sub b a))
                           (dd (kn-dot d d))
                           (f (if (> dd 0.0d0) (max 0.0d0 (min 1.0d0 (/ (kn-dot (kn-sub m a) d) dd))) 0.0d0)))
                      (when (< (kn-dist m (kn-go a d f)) tol) (setq hit t items nil)))
                    (setq items (cdr items)))
                  hit))
              others))))

;; Alle Nahtstuecke zwischen Grundflaeche und einer Flaeche.
(defun kn-find-segments (f0 f1 edges0)
  (let* ((edges1 (kn-face-edges f1 :on1)) (out nil) (*kn-loose* 0) (*kn-reach* nil))
    (labels ((kn-total () (let ((sum 0.0d0)) (dolist (s out sum) (incf sum (nth 5 s)))))
             (kn-scan (curves)
               (dolist (c curves)
                 (dolist (r (kn-ranges c f0 f1))
                   (let ((seg (kn-segment c r f0 f1)))
                     (when (and seg (not (kn-covered-p seg out))) (push seg out)))))))
      (kn-scan edges1)
      (kn-scan edges0)
      ;; Mit Spalt an beiden Flaechen noch einmal suchen, wenn das mehr bringt.
      ;; Sonst bleibt das genauere Ergebnis.
      (when (> *kn-loose* 2)
        (let ((strict out) (sum (kn-total)))
          (setq out nil *kn-reach* t)
          (kn-scan edges1)
          (kn-scan edges0)
          (unless (> (kn-total) (+ sum (* 4.0d0 *kn-max-gap*))) (setq out strict))
          (setq *kn-reach* nil)))
      (unless (or out (kn-beside-p f0 f1)) (kn-scan (kn-intersection-curves f0 f1 (kn-all-edges f1 :on1 edges1)))))
    (reverse out)))

;; ----------------------------------------------------------------------
;; Schenkel
;; ----------------------------------------------------------------------
;; Gleichschenkliges Profil: a ist die Hoehe des Dreiecks ueber der Wurzel.
(defun kn-leg (s a)
  (min (/ a (cos (/ (kn-alpha s) 2.0d0))) (* *kn-max-leg* a)))
;; Hoehe des oberen Nahtrandes ueber der Grundflaeche
(defun kn-height (s a) (* (kn-leg s a) (sin (kn-alpha s))))

;; Dreieck (Wurzel Punkt0 Punkt1). H gibt bei Nahtzuegen mit Ecken eine
;; gemeinsame Hoehe vor, damit verschieden geneigte Seiten zusammenpassen.
(defun kn-triangle (s a h)
  (list (kn-root s) (kn-go (kn-root s) (kn-r0 s) (kn-leg s a))
        (kn-go (kn-root s) (kn-r1 s) (if h (/ h (sin (kn-alpha s))) (kn-leg s a)))))

;; Anteil des Soll-Schenkels, der an einer Stelle auf beide Flaechen passt.
(defun kn-fit (s a f0 f1)
  (let ((z (kn-leg s a)))
    (labels ((kn-fits (k) (let ((d (* k z)))
                       (and (kn-on-face-p f0 (kn-go (kn-root s) (kn-r0 s) d) (+ 0.05d0 (* 0.5d0 d)))
                            (kn-on-face-p f1 (kn-go (kn-root s) (kn-r1 s) d) (+ 0.05d0 (* 0.5d0 d)))))))
      ;; 0.999: Der Schenkel darf genau bis zur Blechkante gehen.
      (if (kn-fits 0.999d0) 1.0d0
        (let ((lo 0.0d0) (hi 0.999d0))
          (dotimes (i 10) (let ((m (/ (+ lo hi) 2.0d0))) (if (kn-fits m) (setq lo m) (setq hi m))))
          lo)))))

;; Groesster Anteil entlang eines Nahtstuecks
(defun kn-segment-fit (seg a f0)
  (let ((best 0.0d0))
    (dolist (s (butlast (cdr (funcall (nth 4 seg) 6))) best)
      (setq best (max best (kn-fit s a f0 (kn-seg-face seg)))))))

;; Ragt ein gebogenes Stueck ueber eine Flaeche hinaus? Der obere Nahtrand darf
;; auf einer Nachbarflaeche desselben Nahtzuges liegen.
;; Stellen naeher als BACK-A/BACK-B an den Enden werden ohnehin angepasst.
(defun kn-curve-over-p (seg segs f0 a back-a back-b)
  (some (lambda (s)
          (let ((q0 (kn-foot f0 (kn-go (kn-root s) (kn-r0 s) (* 0.98d0 (kn-leg s a)))))
                (p1 (kn-go (kn-root s) (kn-r1 s) (* 0.98d0 (kn-leg s a)))))
            (not (and q0 (kn-on-face-p f0 (first q0) *kn-on-tol*)
                      ;; Neben einer Rundung liegt der Punkt oft knapp daneben.
                      (some (lambda (o)
                              (or (not (kn-plane-p (kn-seg-face o)))
                                  (let ((q1 (kn-foot (kn-seg-face o) p1)))
                                    (and q1 (kn-on-face-p (kn-seg-face o) (first q1) *kn-on-tol*)))))
                            (cons seg segs))))))
        (remove-if (lambda (s)
                     (or (< (kn-dist (kn-root s) (kn-root (kn-start seg))) back-a)
                         (< (kn-dist (kn-root s) (kn-root (kn-end seg))) back-b)))
                   (butlast (cdr (funcall (nth 4 seg) 12))))))

;; ----------------------------------------------------------------------
;; Verbindungen: (Art Ecke Eckkante Drehwinkel)
;; Art: :smooth, :bridge, :convex, :concave
;; ----------------------------------------------------------------------
(defun kn-solve3 (n0 d0 n1 d1 n2 d2)
  ;; Schnittpunkt dreier Ebenen n*x = d
  (let* ((c12 (kn-cross n1 n2)) (det (kn-dot n0 c12)))
    (when (> (abs det) 0.02d0)
      (kn-mul (kn-add (kn-mul c12 d0) (kn-add (kn-mul (kn-cross n2 n0) d1) (kn-mul (kn-cross n0 n1) d2)))
              (/ 1.0d0 det)))))

(defun kn-joint (a b f0 &optional far)
  ;; Verbindung vom Ende von A zum Anfang von B oder NIL. Mit FAR duerfen die
  ;; Enden weiter auseinander liegen (Abstand FAR).
  (let* ((ea (kn-end a)) (sb (kn-start b)) (dist (kn-dist (kn-root ea) (kn-root sb)))
         (reach (or far (max 2.0d0 *kn-max-gap*))))
    (when (and (<= dist reach) (> (kn-dot (kn-n0 ea) (kn-n0 sb)) 0.8d0))
      (let ((phi (kn-turn-angle (kn-across (kn-t ea) (kn-n0 ea)) (kn-across (kn-t sb) (kn-n0 ea)) (kn-n0 ea))))
        (cond
          ((< (abs (kn-deg phi)) 3.0d0)
           (list (if (< dist 0.02d0) :smooth :bridge) nil nil phi dist))
          ((> (abs (kn-deg phi)) 165.0d0) nil)
          (t
           ;; Ecke = Schnittpunkt der Grundflaeche mit beiden Flaechen.
           (let ((c (kn-mix (kn-root ea) (kn-root sb) 0.5d0)) (nc nil) (na nil) (nb nil))
             (dotimes (i 6)
               (when c
                 (let ((p0 (kn-foot f0 c)) (pa (kn-foot (kn-seg-face a) c)) (pb (kn-foot (kn-seg-face b) c)))
                   (if (and p0 pa pb)
                       (progn (setq nc (second p0) na (second pa) nb (second pb))
                              (setq c (kn-solve3 nc (kn-dot nc (first p0)) na (kn-dot na (first pa))
                                                 nb (kn-dot nb (first pb)))))
                     (setq c nil)))))
             (let* ((e (and c (kn-unit (kn-cross na nb)))) (up (and e (kn-dot e nc))))
               (when (and e (> (abs up) 0.25d0)
                          (< (max (kn-dist c (kn-root ea)) (kn-dist c (kn-root sb))) (* 2.0d0 reach)))
                 (when (< up 0.0d0) (setq e (kn-mul e -1.0d0)))
                 (list (if (> phi 0.0d0) :convex :concave) c e phi dist nc))))))))))

;; Nahtzuege: Liste von (Nahtstuecke Verbindungen geschlossen). Verbindung i
;; liegt hinter Stueck i.
(defun kn-chains (segs f0 joint-of)
  (let* ((v (coerce segs 'vector)) (n (length v)) (cands nil)
         (next (make-array n)) (joint (make-array n)) (prev (make-array n)) (used (make-array n)) (out nil))
    (dotimes (i n) (setf (aref next i) nil (aref joint i) nil (aref prev i) nil (aref used i) nil))
    (dotimes (i n)
      (dotimes (j n)
        (unless (and (= i j) (eq (kn-kind (aref v i)) :line))
          (let ((jt (funcall joint-of (aref v i) (aref v j) f0)))
            (when (and jt (or (/= i j) (eq (first jt) :smooth))) (push (list (nth 4 jt) i j jt) cands))))))
    (dolist (c (sort cands (lambda (x y) (< (first x) (first y)))))
      (let ((i (second c)) (j (third c)))
        (unless (or (aref next i) (aref prev j))
          (setf (aref next i) j (aref prev j) i (aref joint i) (fourth c)))))
    (labels ((kn-follow (start)
               (let ((i start) (items nil) (joints nil))
                 (loop while (and i (not (aref used i))) do
                   (progn (setf (aref used i) t)
                          (push (aref v i) items) (push (aref joint i) joints)
                          (setq i (aref next i))))
                 (push (list (reverse items) (reverse joints) (if i t nil)) out))))
      (dotimes (i n) (unless (aref prev i) (kn-follow i)))
      (dotimes (i n) (unless (aref used i) (kn-follow i))))
    (reverse out)))

;; ----------------------------------------------------------------------
;; Koerper planen: (:loft Dreieck Dreieck) und (:turn Dreieck Mitte Achse Winkel).
;; Die Koerper eines Nahtstuecks bilden eine Gruppe (Koerper Raupen).
;; ----------------------------------------------------------------------
;; Profil an gewoelbten Flaechen etwas in das Bauteil hinein vergroessern.
;; Die Sichtflaeche der Naht bleibt gleich; das Bauteil wird spaeter abgezogen.
(defun kn-push-in (tri n0 n1 d0 d1)
  (if (and (<= d0 0.0d0) (<= d1 0.0d0)) tri
    (let* ((r (first tri)) (p (second tri)) (q (third tri))
           (h0 (kn-dot n0 (kn-sub q r))) (h1 (kn-dot n1 (kn-sub p r))) (f0 (/ d0 h0)) (f1 (/ d1 h1)))
      (list (kn-go (kn-go r (kn-sub p r) (- f1)) (kn-sub q r) (- f0))
            (kn-go p (kn-sub p q) f0) (kn-go q (kn-sub q p) f1)))))

;; Woelbung der beiden Flaechen unter den Schenkeln: (Eindringtiefe0
;; Eindringtiefe1 abziehen0 abziehen1)
(defun kn-bulge (seg f0 a h)
  (let ((d0 0.0d0) (d1 0.0d0) (cut0 nil) (cut1 nil) (f1 (kn-seg-face seg)))
    (dolist (s (if (eq (kn-kind seg) :free) (kn-sections seg) (list (kn-start seg))))
      (let ((tri (kn-triangle s a h)))
        (dolist (k '(0.5d0 1.0d0))
          (let* ((p (kn-mix (first tri) (second tri) k)) (q (kn-mix (first tri) (third tri) k))
                 (fp (kn-foot f0 p)) (fq (kn-foot f1 q))
                 (x (if fp (kn-dot (kn-sub (first fp) p) (kn-n0 s)) 0.0d0))
                 (y (if fq (kn-dot (kn-sub (first fq) q) (kn-n1 s)) 0.0d0)))
            (when (> (abs x) 0.005d0) (setq cut0 t d0 (max d0 (- 0.02d0 x))))
            (when (> (abs y) 0.005d0) (setq cut1 t d1 (max d1 (- 0.02d0 y))))))))
    ;; Sehnen einer Raumkurve liegen nicht genau auf gewoelbten Flaechen.
    (when (eq (kn-kind seg) :free)
      (unless (kn-plane-p f0) (setq cut0 t d0 (+ d0 0.1d0)))
      (unless (kn-plane-p f1) (setq cut1 t d1 (+ d1 0.1d0))))
    (list d0 d1 cut0 cut1)))

(defun kn-tri-same-p (a b) (every (lambda (p q) (< (kn-dist p q) 0.005d0)) a b))

;; Liegt Dreieck B in Richtung DIR ueberall vor A?
(defun kn-ahead-p (a b dir least)
  (every (lambda (p q) (> (kn-dot (kn-sub q p) dir) least)) a b))

;; Eckfuellung um eine Aussenecke, aussen als Kreisbogen.
(defun kn-corner-pieces (c e nc r0a za zb h d0 phi)
  (let* ((apex (kn-go c e (/ h (kn-dot e nc)))) (grow (/ (+ h d0) h)))
    (labels ((kn-down (p) (kn-go apex (kn-sub p apex) grow)))
      (if (and (kn-same-dir-p e nc) (< (abs (- za zb)) 0.01d0))
          (list (list :turn (list (kn-down c) (kn-down (kn-go c r0a za)) apex) c nc phi))
        ;; Schraege Ecke: Kegel aus schmalen Pyramiden mit gestutzter Spitze.
        (let* ((n (max 2 (ceiling (/ (kn-deg phi) 10.0d0)))) (side (kn-cross nc r0a)) (pts nil) (out nil))
          (dotimes (i (1+ n))
            (let* ((f (/ i (* 1.0d0 n))) (w (* f phi)) (z (+ za (* f (- zb za)))))
              (push (kn-go c (kn-add (kn-mul r0a (cos w)) (kn-mul side (sin w))) z) pts)))
          (setq pts (reverse pts))
          (dotimes (i n)
            (let ((low (mapcar #'kn-down (list c (nth i pts) (nth (1+ i) pts)))))
              (push (list :loft low (mapcar (lambda (p) (kn-mix apex p 0.01d0)) low)) out)))
          (reverse out))))))

(defun kn-shrink (tri part0 part1)
  (list (first tri) (kn-mix (first tri) (second tri) part0) (kn-mix (first tri) (third tri) part1)))

;; Schraege Enden duerfen sich am Schenkel nicht ueberkreuzen.
(defun kn-keep-apart (ta tb dir)
  (dolist (k '(1 2))
    (let* ((p (nth k ta)) (q (nth k tb)) (d (kn-dot (kn-sub q p) dir)))
      (when (and (< d 0.1d0) (> (kn-dot (kn-sub (first tb) (first ta)) dir) 0.2d0))
        (let ((x (* 0.5d0 (- 0.1d0 d))))
          (setf (nth k ta) (kn-go p dir (- x)) (nth k tb) (kn-go q dir x)))))))

;; Ragt ein gerades Stueck zwischen seinen Enden ueber eine Flaeche hinaus?
;; Bei verbundenen Stuecken (LINKED) liegt der obere Rand an den Enden oft schon
;; auf der Nachbarflaeche und wird dort nicht geprueft.
(defun kn-overhang-p (ta tb f0 f1 linked)
  (some (lambda (k)
          (let ((face (if (= k 1) f0 f1)))
            (some (lambda (f)
                    (let ((q (kn-foot face (kn-mix (kn-mix (first ta) (nth k ta) 0.98d0)
                                                   (kn-mix (first tb) (nth k tb) 0.98d0) f))))
                      (not (and q (kn-on-face-p face (first q) *kn-on-tol*)))))
                  (if (and linked (= k 2)) '(0.25d0 0.5d0 0.75d0) '(0.05d0 0.25d0 0.5d0 0.75d0 0.95d0)))))
        '(1 2)))

(defun kn-line-pieces (ta tb dir)
  (when (kn-ahead-p ta tb dir 0.001d0) (list (list :loft ta tb))))

;; Raumkurve: Querschnitte weglassen, die ueber ein schraeges Ende hinausragen.
(defun kn-free-pieces (tris first-tri last-tri dir-a dir-b)
  (labels ((kn-normal (tri dir)
             (let ((n (kn-unit (kn-cross (kn-sub (second tri) (first tri)) (kn-sub (third tri) (first tri))))))
               (when n (if (< (kn-dot n dir) 0.0d0) (kn-mul n -1.0d0) n))))
           (kn-clear-p (tri border n)
             (let ((m (kn-normal tri n)))
               (and m (every (lambda (p) (> (kn-dot (kn-sub p (first border)) n) 0.02d0)) tri)
                    (every (lambda (p) (< (kn-dot (kn-sub p (first tri)) m) -0.02d0)) border)))))
    (let ((items (butlast (cdr tris))) (na (kn-normal first-tri dir-a)) (nb (kn-normal last-tri dir-b)) (out nil))
      (loop while (and items na (not (kn-clear-p (first items) first-tri na))) do (setq items (cdr items)))
      (loop while (and items nb (not (kn-clear-p (first (last items)) last-tri (kn-mul nb -1.0d0)))) do
        (setq items (butlast items)))
      (setq items (cons first-tri (append items (list last-tri))))
      (loop while (cdr items) do
        (progn (push (list :loft (first items) (second items)) out) (setq items (cdr items))))
      (reverse out))))

;; ----------------------------------------------------------------------
;; Freie Nahtenden: buendig mit der Kante abschliessen, an der die Flaeche
;; aufhoert, auch wenn diese Kante schraeg zur Naht laeuft.
;; ----------------------------------------------------------------------
(defun kn-rotate-vec (v axis w)
  (kn-add (kn-mul v (cos w))
          (kn-add (kn-mul (kn-cross axis v) (sin w)) (kn-mul axis (* (kn-dot axis v) (- 1.0d0 (cos w)))))))
(defun kn-rotate-pnt (p c axis w) (kn-add c (kn-rotate-vec (kn-sub p c) axis w)))
(defun kn-rotate-section (s c axis w)
  (list (kn-rotate-pnt (kn-root s) c axis w) (kn-rotate-vec (kn-n0 s) axis w) (kn-rotate-vec (kn-n1 s) axis w)
        (kn-rotate-vec (kn-t s) axis w) (kn-rotate-vec (kn-r0 s) axis w) (kn-rotate-vec (kn-r1 s) axis w)
        (kn-alpha s) (kn-gap s) (nth 8 s)))

;; Zwei Stuecke, die glatt auf derselben Geraden oder demselben Kreis weiterlaufen
;; (Kanten sind oft geteilt), zu einem zusammenfassen; sonst NIL.
(defun kn-merge (a b)
  (let ((sa (kn-start a)) (sb (kn-end b)) (ea (kn-end a)) (ba (kn-start b)) (fa (kn-seg-face a)) (fb (kn-seg-face b))
        (len (+ (nth 5 a) (nth 5 b))))
    (when (and (eq (kn-kind a) (kn-kind b)) (or (eq (first fa) (first fb)) (kn-same-surface-p fa fb))
               (kn-same-dir-p (kn-n0 ea) (kn-n0 ba)) (kn-same-dir-p (kn-n1 ea) (kn-n1 ba)))
      (case (kn-kind a)
        (:line
         (when (kn-line-p (list sa ea ba sb))
           (list :line (list sa sb) fa nil
                 (lambda (n)
                   (let ((secs nil))
                     (dotimes (i (1+ n))
                       (push (cons (kn-mix (kn-root sa) (kn-root sb) (/ i (* 1.0d0 n))) (cdr sa)) secs))
                     (reverse secs)))
                 len)))
        (:arc
         (let* ((x (kn-arc a)) (y (kn-arc b)) (c (first x)) (axis (second x)) (w (min (* 2.0d0 pi) (+ (third x) (third y)))))
           (when (and (kn-same-dir-p axis (second y))
                      (< (kn-len (kn-across (kn-sub (first y) c) axis)) 0.01d0)
                      (< (abs (- (kn-dist (kn-root sa) c) (kn-dist (kn-root sb) c))) 0.01d0))
             (list :arc (list sa sb) fa (list c axis w)
                   (lambda (n)
                     (let ((secs nil))
                       (dotimes (i (1+ n)) (push (kn-rotate-section sa c axis (* w (/ i (* 1.0d0 n)))) secs))
                       (reverse secs)))
                   len))))
        (t nil)))))

(defun kn-merge-all (segs joints)
  (let ((out (list (first segs))) (jts nil) (js joints))
    (dolist (s (cdr segs))
      (let ((m (and (eq (first (first js)) :smooth) (kn-merge (first out) s))))
        (if m (setq out (cons m (cdr out)))
          (setq out (cons s out) jts (cons (first js) jts))))
      (setq js (cdr js)))
    (list (reverse out) (append (reverse jts) js))))

;; P um X in Nahtrichtung verschieben, bei einem Bogen mitdrehen.
(defun kn-slide (seg s p x)
  (let ((arc (kn-arc seg)))
    (if (null arc) (kn-go p (kn-t s) x)
      (kn-rotate-pnt p (first arc) (second arc)
                     (/ x (kn-len (kn-across (kn-sub (kn-root s) (first arc)) (second arc))))))))

;; Weg von P nach aussen (SIGN * Nahtrichtung), bis die Flaeche aufhoert.
;; Negativ, wenn P schon daneben liegt. Begrenzt auf +-CAP.
(defun kn-exit (face seg s p sign cap)
  (labels ((kn-on-at (x)
             (let ((q (kn-foot face (kn-slide seg s p (* sign x)))))
               (and q (kn-on-face-p face (first q) *kn-on-tol*)))))
    (let* ((inside (if (kn-on-at 0.0d0) t nil)) (delta (/ cap (if inside 16.0d0 -16.0d0))) (x0 0.0d0) (x1 nil))
      (dotimes (i 16)
        (unless x1
          (let ((x (* delta (1+ i))))
            (if (eq inside (if (kn-on-at x) t nil)) (setq x0 x) (setq x1 x)))))
      (if (null x1) (* delta 16.0d0)
        (progn
          (dotimes (i 14)
            (let ((m (/ (+ x0 x1) 2.0d0)))
              (if (eq inside (if (kn-on-at m) t nil)) (setq x0 m) (setq x1 m))))
          (/ (+ x0 x1) 2.0d0))))))

;; Verlauf der Flaechenkante am Nahtende: (Lage an der Wurzel, Steigung), oder
;; NIL, wenn die Flaeche hier gar nicht aufhoert.
(defun kn-end-line (face seg s dir z sign cap)
  (let* ((m (second (funcall (nth 4 seg) 2))) (lead (or (and m (kn-lead face (kn-root m) (if (eq face (kn-seg-face seg)) (kn-r1 m) (kn-r0 m)) *kn-on-tol*)) 0.0d0))
         (near (max (* 0.1d0 z) (+ 0.1d0 lead) (+ 0.1d0 (/ (kn-gap s) (sin (kn-alpha s)))))) (mid (* 0.5d0 (+ near z))))
    (when (< near (* 0.8d0 z))
      (labels ((kn-exit-at (u) (kn-exit face seg s (kn-go (kn-root s) dir u) sign cap)))
        (let* ((next (+ near (* 0.15d0 z))) (xn (kn-exit-at near)) (xa (kn-exit-at next))
               (xm (kn-exit-at mid)) (xz (kn-exit-at z))
               (slope (/ (- xa xn) (- next near))) (x0 (- xn (* near slope))))
          (when (< (abs x0) 1.0d0)
            (let ((direct (min (/ (- xm x0) mid) (/ (- xz x0) z))))
              ;; Dritter Wert: Steigung der Kante unmittelbar an der Wurzel.
              (list x0 direct (if (> (* z (- slope direct)) 0.3d0) slope direct)))))))))

;; Hilfskoerper zum Abschneiden: der Bereich jenseits der Linie P + E in
;; Richtung SIGN * Nahtrichtung. L begrenzt ihn, damit er keine andere Stelle
;; der Naht trifft.
(defun kn-block (p e s z sign l)
  (let* ((n (kn-n0 s)) (m (kn-unit (kn-cross e n))) (o (kn-go p n (- z))))
    (when m
      (when (< (* sign (kn-dot m (kn-t s))) 0.0d0) (setq m (kn-mul m -1.0d0)))
      (let ((tri (list (kn-go o e (- l)) (kn-go o e l) (kn-go o m l))))
        (list :loft tri (mapcar (lambda (q) (kn-go q n (* 3.0d0 z))) tri))))))

;; Hilfskoerper hinter der Kante, an der die ebene Grundflaeche unter dem
;; Nahtrand aufhoert.
(defun kn-edge-block (face seg s z zm sign cap l)
  (when (kn-plane-p face)
    (let ((pts nil))
      (dolist (u (list z (* 0.9d0 z)))
        (let* ((p (kn-go (kn-root s) (kn-r0 s) u)) (x (kn-exit face seg s p sign cap)))
          (when (< (abs x) (* 0.99d0 cap)) (push (kn-slide seg s p (* sign x)) pts))))
      (when (cdr pts)
        (let ((e (kn-unit (kn-sub (second pts) (first pts)))))
          (and e (kn-block (second pts) e s zm sign l)))))))

;; Enddreieck passend zu den Flaechenkanten oder NIL, wenn nichts zu aendern ist.
(defun kn-trim-end (seg f0 a h at-end)
  (let* ((s (if at-end (kn-end seg) (kn-start seg))) (sign (if at-end 1.0d0 -1.0d0)) (f1 (kn-seg-face seg))
         (tri (kn-triangle s a h)) (z0 (kn-dist (first tri) (second tri))) (z1 (kn-dist (first tri) (third tri)))
         (zm (max z0 z1)) (cap (* 4.0d0 zm)) (c (cos (kn-alpha s)))
         (e0 (kn-end-line f0 seg s (kn-r0 s) z0 sign cap)) (e1 (kn-end-line f1 seg s (kn-r1 s) z1 sign cap)))
    (when (or e0 e1)
      (let* ((xr (cond ((and e0 e1) (min (first e0) (first e1))) (e0 (first e0)) (t (first e1))))
             ;; Hoert nur eine Flaeche auf, liegt das Nahtende in der Ebene
             ;; senkrecht auf dieser Flaeche durch ihre Kante.
             (m0 (and e0 (if (kn-plane-p f0) (third e0) (second e0))))
             (x0 (+ xr (if e0 (* m0 z0) (* (second e1) z0 c))))
             (x1 (+ xr (if e1 (* (second e1) z1) (* m0 z1 c)))) (blocks nil) (toe0 nil)
             (exit0 (kn-exit f0 seg s (second tri) sign cap))
             ;; So weit geht die andere Flaeche am Nahtende noch weiter.
             (wall (kn-exit f1 seg s (kn-go (kn-root s) (kn-r1 s) (+ (* 0.1d0 z1) (/ (kn-gap s) (sin (kn-alpha s))))) sign cap)))
        ;; Liegt eine Ecke der Grundflaeche unter der Naht, reicht ein ebener
        ;; Abschluss nicht: den Rest spaeter abschneiden.
        (when (< exit0 (- x0 0.1d0))
          (let ((cut (kn-edge-block f0 seg s z0 zm sign cap (+ 1.0d0 zm (* 2.0d0 (- x0 exit0)))))) (when cut (setq blocks (list cut) toe0 exit0))))
        (unless blocks (setq x0 (if e0 (+ xr (* (second e0) z0)) (min x0 exit0))))
        ;; Entlang der Kante nicht ueber das Ende der anderen Flaeche hinaus.
        (when (and e0 (> x0 (+ (max xr wall) 0.1d0)))
          (let ((cut (and (kn-plane-p f0)
                          (kn-block (kn-go (kn-slide seg s (kn-root s) (* sign (max xr wall))) (kn-r0 s) (* 0.5d0 z0))
                                    (kn-r0 s) s zm sign (+ 1.0d0 (* 0.5d0 z0) (- x0 (max xr wall)))))))
            (if cut (setq blocks (cons cut blocks) toe0 (min (max xr wall) (or toe0 x0))) (setq x0 (max xr wall)))))
        (unless e1 (setq x1 (min x1 (kn-exit f1 seg s (third tri) sign cap))))
        (when (< (abs xr) 0.06d0) (setq xr 0.0d0))
        (when (< (abs (- x0 xr)) 0.06d0) (setq x0 xr))
        (when (< (abs (- x1 xr)) 0.06d0) (setq x1 xr))
        (setq x0 (max (- cap) (min cap x0)) x1 (max (- cap) (min cap x1)))
        (unless (and (= 0.0d0 xr x0 x1) (null blocks))
          (list (mapcar (lambda (p x) (kn-slide seg s p (* sign x))) tri (list xr x0 x1))
                (max 0.0d0 (- (min xr x0 x1))) blocks
                ;; Dreieck fuer die Pruefung auf Ueberstand
                (mapcar (lambda (p x) (kn-slide seg s p (* sign x))) tri (list xr (min x0 (or toe0 x0)) x1))))))))

;; Bogen mit schraegem Ende: das Endstueck wird zur Raumkurve, der Rest bleibt
;; ein sauberer Drehkoerper. Liefert die Stuecke in Nahtrichtung oder NIL.
(defun kn-split-arc (seg back at-end)
  (let* ((arc (kn-arc seg)) (c (first arc)) (axis (second arc)) (total (third arc)) (s (kn-start seg))
         (r (kn-len (kn-across (kn-sub (kn-root s) c) axis))) (w (+ (/ back r) (kn-rad 2.0d0))))
    (when (< w (- total (kn-rad 5.0d0)))
      (labels ((kn-at (v)
                 (kn-rotate-section s c axis v))
               (kn-part (from to)
                 (let* ((n (max 2 (ceiling (/ (- to from) (min (kn-rad 10.0d0) (* 2.0d0 (acos (max 0.5d0 (- 1.0d0 (/ 0.1d0 r))))))))))
                        (secs nil))
                   (dotimes (i (1+ n)) (push (kn-at (+ from (* (/ i (* 1.0d0 n)) (- to from)))) secs))
                   (list :free (reverse secs) (kn-seg-face seg) nil (nth 4 seg) (* r (- to from)))))
               (kn-rest (from to)
                 (list :arc (list (kn-at from) (kn-at to)) (kn-seg-face seg) (list c axis (- to from))
                       (nth 4 seg) (* r (- to from)))))
        (if at-end (list (kn-rest 0.0d0 (- total w)) (kn-part (- total w) total))
          (list (kn-part 0.0d0 w) (kn-rest w total)))))))

;; ----------------------------------------------------------------------
;; Enge Rundungen in Innenecken (Radius kleiner als der Schenkel)
;; ----------------------------------------------------------------------
;; Profil an der Drehachse abschneiden: Die Naht fuellt die Rundung bis zur Mitte.
(defun kn-clip-turn (tri c axis)
  (let ((x (kn-unit (kn-across (kn-sub (first tri) c) axis))) (out nil) (prev (third tri)))
    (labels ((kn-u (p) (kn-dot (kn-sub p c) x)))
      (if (or (null x) (every (lambda (p) (> (kn-u p) -0.000001d0)) tri)) tri
        (progn
          (dolist (p tri)
            (let ((ua (kn-u prev)) (ub (kn-u p)))
              (when (or (and (> ua 0.0001d0) (< ub -0.0001d0)) (and (< ua -0.0001d0) (> ub 0.0001d0)))
                (push (kn-mix prev p (/ ua (- ua ub))) out))
              (when (>= ub -0.0001d0) (push p out)))
            (setq prev p))
          (reverse out))))))

;; Groesster Anteil des Schenkels K (0 oder 1), bei dem die Profile einer
;; Raumkurve nicht rueckwaerts laufen.
(defun kn-forward-part (secs a h k)
  (let ((part 1.0d0) (items secs))
    (loop while (cdr items) do
      (let* ((sa (first items)) (sb (second items)) (d (kn-sub (kn-root sb) (kn-root sa))) (dd (kn-dot d d))
             (step-of (kn-dot (kn-sub (nth (1+ k) (kn-triangle sb a h)) (nth (1+ k) (kn-triangle sa a h))) d)))
        (when (and (> dd 0.0d0) (< step-of (* 0.1d0 dd)))
          (setq part (min part (/ (* 0.9d0 dd) (- dd step-of)))))
        (setq items (cdr items))))
    part))

;; Enge schraege Rundung zwischen zwei geraden Stuecken: Rundung weglassen und
;; die geraden Stuecke auf Gehrung verlaengern. Liefert (Stuecke Verbindungen).
(defun kn-skip-tight (segs joints closed f0 a)
  (let ((i 1))
    (loop while (< i (- (length segs) (if closed 0 1))) do
      (let* ((n (length segs)) (seg (nth i segs)) (k (mod (1+ i) n)) (pa (nth (1- i) segs)) (pb (nth k segs)) (jt nil))
        (when (and (> n 2) (eq (kn-kind seg) :free) (eq (kn-kind pa) :line) (eq (kn-kind pb) :line)
                   (eq (first (nth (1- i) joints)) :smooth) (eq (first (nth i joints)) :smooth)
                   (< (min (kn-forward-part (kn-sections seg) a nil 0) (kn-forward-part (kn-sections seg) a nil 1)) 1.0d0)
                   (> (min (nth 5 pa) (nth 5 pb)) (* 2.5d0 (kn-leg (kn-end pa) a))))
          (setq jt (kn-joint pa pb f0 (+ 1.0d0 (kn-dist (kn-root (kn-end pa)) (kn-root (kn-start pb)))))))
        (if (and jt (eq (first jt) :concave))
            (setq segs (append (subseq segs 0 i) (nthcdr (1+ i) segs))
                  joints (append (subseq joints 0 (1- i)) (list jt) (nthcdr (1+ i) joints)))
          (incf i))))
    (list segs joints)))

;; ----------------------------------------------------------------------
;; Unterbrochene Naht: einen Nahtzug in kurze Zuege teilen. Ein Zug ist dann
;; (Nahtstuecke Verbindungen geschlossen Anfang-gerade Ende-gerade); gerade
;; Enden liegen mitten in der Naht und werden nicht an Kanten angepasst.
;; ----------------------------------------------------------------------
(defun kn-seg-length (seg)
  (case (kn-kind seg)
    (:line (kn-dist (kn-root (kn-start seg)) (kn-root (kn-end seg))))
    (:arc (let ((arc (kn-arc seg)))
            (* (third arc) (kn-len (kn-across (kn-sub (kn-root (kn-start seg)) (first arc)) (second arc))))))
    (t (let ((sum 0.0d0) (secs (funcall (nth 4 seg) 60)))
         (loop while (cdr secs) do
           (progn (incf sum (kn-dist (kn-root (first secs)) (kn-root (second secs)))) (setq secs (cdr secs))))
         sum))))

;; Raumkurve: Lage (0..1) zum Laengenanteil W
(defun kn-free-place (seg w)
  (let* ((secs (funcall (nth 4 seg) 60)) (n (1- (length secs))) (left (* w (kn-seg-length seg))) (i 0) (out nil))
    (loop while (and (null out) (cdr secs)) do
      (let ((d (kn-dist (kn-root (first secs)) (kn-root (second secs)))))
        (if (and (> d 0.0d0) (<= left d)) (setq out (/ (+ i (/ left d)) (* 1.0d0 n)))
          (setq left (- left d) i (1+ i) secs (cdr secs)))))
    (or out 1.0d0)))

;; Teil eines Nahtstuecks zwischen den Laengenanteilen U und V
(defun kn-seg-part (seg u v)
  (let ((len (* (- v u) (kn-seg-length seg))) (sa (kn-start seg)) (sb (kn-end seg)) (arc (kn-arc seg)))
    (labels ((kn-at (w)
               (cond ((<= w 0.0d0) sa)
                     ((>= w 1.0d0) sb)
                     (arc (kn-rotate-section sa (first arc) (second arc) (* w (third arc))))
                     (t (cons (kn-mix (kn-root sa) (kn-root sb) w) (cdr sa)))))
             (kn-row (n)
               (let ((secs nil))
                 (dotimes (i (1+ n)) (push (kn-at (+ u (* (/ i (* 1.0d0 n)) (- v u)))) secs))
                 (reverse secs))))
      (cond
        ((and (<= u 0.0d0) (>= v 1.0d0)) seg)
        ((eq (kn-kind seg) :free)
         (let* ((gen (nth 4 seg)) (pu (kn-free-place seg u)) (pv (kn-free-place seg v))
                (part (lambda (n) (funcall gen n pu pv))))
           (list :free (funcall part (kn-free-count (funcall part 18) len)) (kn-seg-face seg) nil part len)))
        (t (list (kn-kind seg) (list (kn-at u) (kn-at v)) (kn-seg-face seg)
                 (and arc (list (first arc) (second arc) (* (- v u) (third arc)))) #'kn-row len))))))

;; Zug zwischen den Laengen FROM und TO
(defun kn-chain-part (segs joints from to square-a square-b)
  (let ((p 0.0d0) (out nil) (jts nil) (js joints) (before nil))
    (dolist (s segs)
      (let* ((len (kn-seg-length s)) (u (max 0.0d0 (/ (- from p) len))) (v (min 1.0d0 (/ (- to p) len))))
        (when (< u 1.0d-6) (setq u 0.0d0))
        (when (> v 0.999999d0) (setq v 1.0d0))
        ;; Winzige Reste an den Enden weglassen, ganze Stuecke nie.
        (when (or (and (= u 0.0d0) (= v 1.0d0)) (> (* (- v u) len) 0.3d0))
          (when out (push before jts))
          (push (kn-seg-part s u v) out))
        (setq p (+ p len) before (first js) js (cdr js))))
    (list (reverse out) (reverse (cons nil jts)) nil square-a square-b)))

;; Anfaenge der Nahtstuecke auf einer Strecke der Laenge LEN, oder NIL fuer eine
;; durchgehende Naht. Die Nahtlaenge gilt genau, der Abstand wird angepasst,
;; damit an beiden Enden eine Naht liegt.
(defun kn-spread (len closed)
  (let* ((l *kn-piece*) (g *kn-space*) (least (if closed 1 2)) (best nil) (count 0)
         (n0 (max least (floor (/ (if closed len (+ len g)) (+ l g))))))
    (dolist (n (list n0 (1+ n0)))
      (let ((x (if closed (- (/ len n) l) (/ (- len (* n l)) (- n 1.0d0)))))
        (when (and (>= x (* 0.25d0 g)) (or (null best) (< (abs (- x g)) (abs (- best g))))) (setq best x count n))))
    (cond
      ((null best) (kn-note "Unterbrochene Naht: Eine Seite ist dafuer zu kurz. Dort ist die Naht durchgehend.") nil)
      ((> count 200) (kn-note "Unterbrochene Naht: Das waeren mehr als 200 Stuecke. Die Naht ist durchgehend.") nil)
      (t (push best *kn-spaces*)
         (let ((out nil)) (dotimes (i count) (push (* i (+ l best)) out)) (reverse out))))))

(defun kn-divide (chain)
  (if (null *kn-piece*) (list chain)
    (let* ((data (kn-merge-all (first chain) (second chain))) (segs (first data)) (joints (second data))
           (closed (third chain)) (total 0.0d0) (from 0.0d0) (spans nil) (js nil))
      (labels ((kn-corner-p (j) (and j (not (member (first j) '(:smooth :bridge)))))
               ;; Stuecke, die sich an einer Ecke treffen, bilden einen Zug.
               (kn-span (a b)
                 (if (and spans (< (- a (second (first spans))) 0.001d0)) (setf (second (first spans)) b)
                   (push (list a b) spans)))
               (kn-side (a b)
                 (let ((starts (kn-spread (- b a) nil)))
                   (if starts (dolist (x starts) (kn-span (+ a x) (+ a x *kn-piece*))) (kn-span a b)))))
        ;; Geschlossener Zug mit Ecken: an einer Ecke beginnen.
        (when (and closed (some #'kn-corner-p joints))
          (loop while (not (kn-corner-p (first (last joints)))) do
            (setq segs (append (cdr segs) (list (first segs))) joints (append (cdr joints) (list (first joints))))))
        (dolist (s segs) (incf total (kn-seg-length s)))
        (if (and closed (not (some #'kn-corner-p joints)))
            ;; Rundum glatt, z.B. Rohr: ein Stueck mittig auf der laengsten Seite.
            (let ((starts (kn-spread total t)) (p 0.0d0) (best 0.0d0) (x0 0.0d0))
              (dolist (s segs)
                (let ((len (kn-seg-length s)))
                  (when (> len (+ best 0.001d0)) (setq best len x0 (+ p (* 0.5d0 (- len *kn-piece*)))))
                  (incf p len)))
              (when (or (< x0 0.0d0) (null (cdr segs))) (setq x0 0.0d0))
              (if starts (dolist (x starts) (push (list (+ x0 x) (+ x0 x *kn-piece*)) spans))
                (push (list 0.0d0 total) spans)))
          (let ((p 0.0d0))
            (setq js joints)
            (dolist (s segs)
              (incf p (kn-seg-length s))
              (when (or (null (cdr js)) (kn-corner-p (first js))) (kn-side from p) (setq from p))
              (setq js (cdr js)))
            ;; Letztes und erstes Stueck treffen sich an der Anfangsecke.
            (when (and closed (cdr spans))
              (setf (second (first spans)) (+ total (second (first (last spans)))))
              (setq spans (butlast spans)))))
        (if (and (null (cdr spans)) (> (- (second (first spans)) (first (first spans))) (- total 0.001d0)))
            (list chain)
          (progn
            (when closed (setq segs (append segs segs) joints (append joints joints)))
            (mapcar (lambda (span)
                      (kn-chain-part segs joints (first span) (second span)
                                     (or closed (> (first span) 0.001d0)) (or closed (< (second span) (- total 0.001d0)))))
                    (reverse spans))))))))

;; Hinweis, wenn der eingegebene Abstand nicht aufgeht
(defun kn-space-note ()
  (when *kn-spaces*
    (let ((lo (apply #'min *kn-spaces*)) (hi (apply #'max *kn-spaces*)))
      (when (> (max (- hi *kn-space*) (- *kn-space* lo)) 0.05d0)
        (kn-note
          (if (< (- hi lo) 0.05d0)
              (format nil "Unterbrochene Naht: Abstand auf ~,1F mm angepasst, damit es an den Enden aufgeht." lo)
            (format nil "Unterbrochene Naht: Abstand auf ~,1F bis ~,1F mm angepasst, damit es an den Enden aufgeht." lo hi)))))))

;; WAVY: Raupen sind hier moeglich.
(defun kn-add-group (groups wavy pieces)
  (if pieces (append groups (list (list pieces wavy))) groups))

;; Ein Nahtzug: (Gruppen Teile-zum-Abziehen Hilfskoerper-zum-Abziehen)
(defun kn-plan-chain (chain f0 a)
  (let* ((segs (first chain)) (joints (second chain)) (closed (third chain)) (n (length segs))
         (longest nil) (fit nil) (corner nil) (first-tri nil) (last-tri nil) (over nil)
         (h nil) (groups nil) (cuts nil) (starts nil) (ends nil))
    (let ((data (kn-merge-all segs joints))) (setq segs (first data) joints (second data)))
    ;; Passt der Schenkel nicht (duennes Blech), die Naht verkleinern.
    (dolist (s segs) (when (or (null longest) (> (nth 5 s) (nth 5 longest))) (setq longest s)))
    (setq fit (kn-segment-fit longest a f0))
    (when (< fit 0.15d0)
      (kn-note "An einer Stelle ist auf den Flaechen kein Platz fuer eine Naht.")
      (return-from kn-plan-chain nil))
    (when (< fit 1.0d0)
      (setq a (* a fit))
      (kn-note (format nil "Zu wenig Platz auf der Flaeche (z.B. duennes Blech): Naht mit a = ~,2F mm erzeugt." a)))
    (let ((data (kn-skip-tight segs joints closed f0 a)))
      (setq segs (first data) joints (second data)
            corner (some (lambda (j) (member (first j) '(:convex :concave))) joints)))
    (when corner
      (setq h 0.0d0)
      (dolist (s segs) (dolist (x (kn-sections s)) (setq h (max h (kn-height x a))))))
    ;; Freie Enden an die Flaechenkanten anpassen.
    (unless (or closed (fourth chain)) (setq first-tri (kn-trim-end (first segs) f0 a h nil)))
    (unless (or closed (fifth chain)) (setq last-tri (kn-trim-end (first (last segs)) f0 a h t)))
    (setq over (some (lambda (s)
                       (and (not (eq (kn-kind s) :line))
                            (kn-curve-over-p s segs f0 a
                              (if (and first-tri (eq s (first segs))) (second first-tri) 0.0d0)
                              (if (and last-tri (eq s (first (last segs)))) (second last-tri) 0.0d0))))
                     segs))
    (unless closed
      (when (and first-tri (eq (kn-kind (first segs)) :arc))
        (let ((parts (kn-split-arc (first segs) (second first-tri) nil)))
          (when parts
            (setq segs (append parts (cdr segs)) joints (cons (list :smooth nil nil 0.0d0 0.0d0) joints)))))
      (when (and last-tri (eq (kn-kind (first (last segs))) :arc))
        (let ((parts (kn-split-arc (first (last segs)) (second last-tri) t)))
          (when parts
            (setq segs (append (butlast segs) parts)
                  joints (append (butlast joints) (list (list :smooth nil nil 0.0d0 0.0d0)) (last joints)))))))
    (setq n (length segs) starts (make-array n) ends (make-array n))
    ;; Enddreiecke: an Ecken vorgegeben, sonst quer zur Naht.
    (dotimes (i n)
      (setf (aref starts i) nil (aref ends i) nil))
    (dotimes (i n)
      (let ((jt (nth i joints)) (sa (nth i segs)) (sb (nth (mod (1+ i) n) segs)))
        (when (and jt (or closed (< i (1- n))) (member (first jt) '(:convex :concave)))
          (let* ((c (second jt)) (e (third jt)) (nc (nth 5 jt))
                 (ea (kn-end sa)) (bb (kn-start sb))
                 (ra (kn-unit (kn-across (kn-r0 ea) nc))) (rb (kn-unit (kn-across (kn-r0 bb) nc)))
                 (za (kn-leg ea a)) (zb (kn-leg bb a)) (apex (kn-go c e (/ h (kn-dot e nc)))))
            (if (eq (first jt) :convex)
                (setf (aref ends i) (list c (kn-go c ra za) apex)
                      (aref starts (mod (1+ i) n)) (list c (kn-go c rb zb) apex))
              ;; Innenecke: Gehrung bei zwei geraden Stuecken.
              (let* ((cc (kn-dot ra rb)) (det (- 1.0d0 (* cc cc)))
                     (m (and (> det 0.001d0)
                             (kn-add c (kn-add (kn-mul ra (/ (- za (* cc zb)) det)) (kn-mul rb (/ (- zb (* cc za)) det)))))))
                (if (and m (eq (kn-kind sa) :line) (eq (kn-kind sb) :line)
                         (> (kn-dist (kn-root (kn-start sa)) c) (+ 0.5d0 (abs (kn-dot (kn-sub m c) (kn-t ea)))))
                         (> (kn-dist (kn-root (kn-end sb)) c) (+ 0.5d0 (abs (kn-dot (kn-sub m c) (kn-t bb))))))
                    (progn
                      (setf (aref ends i) (list c m apex) (aref starts (mod (1+ i) n)) (list c m apex))
                      ;; Die Gehrung reicht hier in eine Rundung hinein.
                      (when (> (nth 4 jt) 0.02d0)
                        (pushnew (second (kn-seg-face sa)) cuts :test #'equal)
                        (pushnew (second (kn-seg-face sb)) cuts :test #'equal)))
                  ;; Sonst ueberlappen lassen und die Bauteile abziehen.
                  (progn (pushnew (second (kn-seg-face sa)) cuts :test #'equal)
                         (pushnew (second (kn-seg-face sb)) cuts :test #'equal))))))
          nil)))
    (when first-tri (setf (aref starts 0) (first first-tri)))
    (when last-tri (setf (aref ends (1- n)) (first last-tri)))
    (dotimes (i n)
      (let* ((seg (nth i segs)) (jt (and (or closed (< i (1- n))) (nth i joints)))
             (nat-a (kn-triangle (kn-start seg) a h)) (nat-b (kn-triangle (kn-end seg) a h))
             (ta (or (aref starts i) nat-a)) (tb (or (aref ends i) nat-b))
             (bulge nil) (d0 0.0d0) (d1 0.0d0) (part0 1.0d0) (part1 1.0d0))
        (when (eq (kn-kind seg) :line)
          (setq ta (copy-list ta) tb (copy-list tb))
          (kn-keep-apart ta tb (kn-t (kn-start seg)))
          (when (kn-overhang-p (if (and first-tri (= i 0)) (fourth first-tri) ta)
                               (if (and last-tri (= i (1- n))) (fourth last-tri) tb) f0 (kn-seg-face seg) (> n 1)) (setq over t)))
        (when (and (eq (kn-kind seg) :arc) (not (and (kn-tri-same-p ta nat-a) (kn-tri-same-p tb nat-b))))
          (setq seg (kn-as-free seg)))
        (when (eq (kn-kind seg) :free)
          (setq part0 (kn-forward-part (kn-sections seg) a h 0) part1 (kn-forward-part (kn-sections seg) a h 1))
          (when (< (min part0 part1) 1.0d0)
            (kn-note "In einer engen Rundung ist die Naht kleiner ausgefuehrt.")
            (unless (aref starts i) (setq ta (kn-shrink ta part0 part1)))
            (unless (aref ends i) (setq tb (kn-shrink tb part0 part1)))))
        (setq bulge (kn-bulge seg f0 a h) d0 (first bulge) d1 (second bulge))
        (when (third bulge) (pushnew (second f0) cuts :test #'equal))
        (when (fourth bulge) (pushnew (second (kn-seg-face seg)) cuts :test #'equal))
        (let* ((sa (kn-start seg)) (sb (kn-end seg))
               (pa (kn-push-in ta (kn-n0 sa) (kn-n1 sa) d0 d1)) (pb (kn-push-in tb (kn-n0 sb) (kn-n1 sb) d0 d1)))
          (setq groups
            (kn-add-group groups t
              (case (kn-kind seg)
                (:line (kn-line-pieces pa pb (kn-t sa)))
                (:arc (let ((arc (kn-arc seg)))
                        (list (list :turn (kn-clip-turn pa (first arc) (second arc)) (first arc) (second arc)
                                    (if (and closed (= n 1)) (* 2.0d0 pi) (third arc))))))
                (t (kn-free-pieces
                     (mapcar (lambda (s) (kn-push-in (kn-shrink (kn-triangle s a h) part0 part1) (kn-n0 s) (kn-n1 s) d0 d1)) (kn-sections seg))
                     pa pb (kn-t sa) (kn-t sb))))))
          (when jt
            (let ((nextseg (nth (mod (1+ i) n) segs)))
              (case (first jt)
                (:convex
                 (let* ((nc (nth 5 jt)) (d (max d0 (first (kn-bulge nextseg f0 a h)))))
                   (setq groups
                     (kn-add-group groups nil
                       (kn-corner-pieces (second jt) (third jt) nc
                         (kn-unit (kn-across (kn-r0 sb) nc)) (kn-leg sb a)
                         (kn-leg (kn-start nextseg) a)
                         h d (fourth jt))))))
                ;; Kleine Luecke zwischen zwei Bauteilen ueberbruecken.
                (:bridge
                 (setq groups (kn-add-group groups nil (kn-line-pieces nat-b (kn-triangle (kn-start nextseg) a h) (kn-t sb)))))
                (otherwise nil)))))))
    (when over (kn-note "Die Naht steht stellenweise ueber eine Flaechenkante ueber."))
    (list groups cuts (append (third first-tri) (third last-tri)))))

;; ----------------------------------------------------------------------
;; Parallele Flaechen nebeneinander (buendiger Stoss): V-Naht
;; Querschnitt wie oben, aber: Wurzel = Mitte der Fuge auf der Oberflaeche,
;; Normale0 = Oberflaechennormale, Normale1 = Richtung in die andere Flaeche;
;; Index 8 = Hoehenversatz der Grundflaeche.
;; ----------------------------------------------------------------------
(defun kn-beside-p (f0 f1)
  (cond
    ((and (kn-plane-p f0) (kn-plane-p f1)) (> (kn-dot (fifth f0) (fifth f1)) 0.996d0))
    ((and (kn-cylinder-p f0) (kn-cylinder-p f1))
     (and (> (abs (kn-dot (fifth f0) (fifth f1))) 0.9999d0)
          (<= (abs (- (sixth f0) (sixth f1))) *kn-max-step*)
          (< (kn-len (kn-across (kn-sub (fourth f1) (fourth f0)) (fifth f0))) *kn-max-step*)))
    (t nil)))

;; Breite der Fuge neben P: Weg in Richtung DIR, bis FACE beginnt, oder NIL.
(defun kn-lead (face p dir tol)
  (labels ((kn-on-at (g) (kn-on-face-p face (kn-go p dir (+ *kn-eps* g)) tol)))
    (if (kn-on-at 0.0d0) 0.0d0
      (let ((lo 0.0d0) (hi nil))
        (dotimes (i 8)
          (unless hi
            (let ((g (* *kn-max-gap* (/ (1+ i) 8.0d0)))) (if (kn-on-at g) (setq hi g) (setq lo g)))))
        (when hi
          (dotimes (i 8) (let ((m (/ (+ lo hi) 2.0d0))) (if (kn-on-at m) (setq hi m) (setq lo m))))
          hi)))))

;; Querschnitt bei F. Fugenbreite und Seite werden bei REF geprueft, weil die
;; Pruefpunkte genau am Kantenende nicht zuverlaessig sind.
(defun kn-beside-section (curve f ref f0 f1)
  (let* ((own1 (not (eq (third curve) :on0))) (own (if own1 f1 f0)) (other (if own1 f0 f1))
         (e (funcall (first curve) f)) (er (funcall (first curve) ref)) (p (first er)))
    (when (and (first e) (second e) p (second er))
      (let* ((fo (kn-foot own p)) (fx (kn-foot other p)) (side (and fo (kn-unit (kn-cross (second er) (second fo))))))
        (when (and side fx (> (kn-dot (second fo) (second fx)) 0.99d0)
                   (<= (abs (kn-dot (kn-sub (first fx) p) (second fo))) *kn-max-step*))
          (let* ((plus (if (kn-on-face-p own (kn-go p side *kn-eps*) *kn-on-tol*) t nil))
                 (minus (if (kn-on-face-p own (kn-go p side (- *kn-eps*)) *kn-on-tol*) t nil))
                 (sign (if plus 1.0d0 -1.0d0))
                 (gap (and (not (eq plus minus)) (kn-lead other p (kn-mul side (- sign)) (+ *kn-max-step* *kn-on-tol*)))))
            (when (and gap (< gap (* 1.7d0 *kn-a*)))
              (let* ((q (first e)) (n (second (kn-foot own q))) (in (and n (kn-unit (kn-cross (second e) n)))))
                (when in
                  (setq in (kn-mul in sign))
                  (let* ((m (kn-go q in (* -0.5d0 gap))) (a (first (kn-foot f0 m))) (b (first (kn-foot f1 m)))
                         (r1 (if own1 in (kn-mul in -1.0d0))))
                    (list (kn-mix a b 0.5d0) n r1 (kn-cross n r1) (kn-mul r1 -1.0d0) r1 pi gap
                          (kn-dot (kn-sub a b) n))))))))))))

;; Beide Flanken einer V-Naht ueber die Blechoberflaeche hinaus verlaengern.
(defun kn-raise (tri a s)
  (if (null *kn-raise*) tri
    (let ((k (+ 1.0d0 (/ (if (eq *kn-raise* :bead) (* 0.125d0 a) (+ *kn-raise* (* 0.5d0 (abs (nth 8 s))))) a))))
      (list (first tri) (kn-mix (first tri) (second tri) k) (kn-mix (first tri) (third tri) k)))))

;; Dreieck (Spitze Punkt0 Punkt1): a tief ins Material, oben 2a breit.
(defun kn-beside-triangle (s a)
  (let ((n (kn-n0 s)) (m (kn-root s)) (half (* 0.5d0 (nth 8 s))))
    (kn-raise (list (kn-go m n (- a)) (kn-go (kn-go m (kn-r0 s) a) n half) (kn-go (kn-go m (kn-r1 s) a) n (- half))) a s)))

;; Anteil von a, der an einer Stelle in Breite und Tiefe passt.
(defun kn-beside-fit (s a f0 f1)
  (let ((best 0.0d0) (l (+ 0.1d0 (* 0.5d0 (kn-gap s)))) (tol (+ *kn-max-step* 0.05d0)))
    (dotimes (i 20)
      (let* ((k (- 1.0d0 (* 0.05d0 i))) (d (* k a 0.999d0)))
        (when (and (= best 0.0d0)
                   (kn-on-face-p f0 (kn-go (kn-root s) (kn-r0 s) d) tol)
                   (kn-on-face-p f1 (kn-go (kn-root s) (kn-r1 s) d) tol)
                   (or (< d (+ l 0.1d0)) (not (fboundp 'sd-get-faces-along-ray))
                       (let ((deep (kn-go (kn-root s) (kn-n0 s) (* -0.98d0 (- d l)))))
                         (and (kn-inside-p (second f0) (kn-go deep (kn-r0 s) l))
                              (kn-inside-p (second f1) (kn-go deep (kn-r1 s) l))))))
          (setq best k))))
    best))

(defun kn-beside-joint (a b f0)
  (let* ((ea (kn-end a)) (sb (kn-start b)) (dist (kn-dist (kn-root ea) (kn-root sb)))
         (phi (and f0 (kn-turn-angle (kn-t ea) (kn-t sb) (kn-n0 ea)))))
    (cond
      ((or (> dist (max 2.0d0 (* 2.0d0 *kn-max-gap*))) (> (abs (kn-deg phi)) 150.0d0)) nil)
      ((< (abs (kn-deg phi)) 3.0d0) (list (if (< dist 0.02d0) :smooth :bridge) nil nil phi dist))
      (t (list :corner
               (kn-go (kn-root ea) (kn-t ea)
                      (/ (kn-dot (kn-sub (kn-root sb) (kn-root ea)) (kn-r1 sb)) (kn-dot (kn-t ea) (kn-r1 sb))))
               nil phi dist)))))

;; Gehrung an einer Ecke der Fuge
(defun kn-beside-corner (c sa sb a)
  (let ((w (kn-mul (kn-add (kn-r1 sa) (kn-r1 sb)) (/ a (+ 1.0d0 (kn-dot (kn-r1 sa) (kn-r1 sb))))))
        (half (* 0.5d0 (nth 8 sa))) (n (kn-n0 sa)))
    (kn-raise (list (kn-go c n (- a)) (kn-go (kn-sub c w) n half) (kn-go (kn-add c w) n (- half))) a sa)))

;; Freies Ende: laeuft die Blechkante schraeg durch das Nahtende, ihr folgen.
(defun kn-beside-end (seg f0 a at-end)
  (let* ((s (if at-end (kn-end seg) (kn-start seg))) (sign (if at-end 1.0d0 -1.0d0)) (cap (* 2.0d0 a))
         (tri (kn-beside-triangle s a)))
    (labels ((kn-shift (face dir)
               (let ((x (kn-exit face seg s (kn-go (kn-root s) dir (* 0.98d0 a)) sign cap))
                     (y (kn-exit face seg s (kn-go (kn-root s) dir (* 0.49d0 a)) sign cap)))
                 (if (and (> (abs x) 0.06d0) (< (abs x) (* 0.98d0 cap)) (< (abs (- x (* 2.0d0 y))) (+ 0.1d0 (* 0.05d0 a)))) x 0.0d0))))
      (let ((x0 (kn-shift f0 (kn-r0 s))) (x1 (kn-shift (kn-seg-face seg) (kn-r1 s))))
        (if (= 0.0d0 x0 x1) nil
          (mapcar (lambda (p x) (kn-slide seg s p (* sign x))) tri (list (* 0.5d0 (+ x0 x1)) x0 x1)))))))

;; Ein Zug aus Stumpfnaehten: Aufbau wie bei KN-PLAN-CHAIN
(defun kn-plan-beside (chain f0 a)
  (let* ((data (kn-merge-all (first chain) (second chain))) (segs (first data)) (joints (second data))
         (closed (third chain)) (n (length segs)) (starts (make-array n)) (ends (make-array n))
         (longest nil) (best 0.0d0) (least 1.0d0) (groups nil))
    (dolist (s segs) (when (or (null longest) (> (nth 5 s) (nth 5 longest))) (setq longest s)))
    (dolist (s (butlast (cdr (funcall (nth 4 longest) 6))))
      (let ((k (kn-beside-fit s a f0 (kn-seg-face longest)))) (setq best (max best k) least (min least k))))
    (when (< best 0.15d0)
      (kn-note "An einer Stelle ist auf den Flaechen kein Platz fuer eine Naht.")
      (return-from kn-plan-beside nil))
    (when (< best 0.999d0)
      (setq a (* a best))
      (kn-note (format nil "Zu wenig Platz (Blech zu schmal oder zu duenn): V-Naht mit ~,2F mm Tiefe erzeugt." a)))
    (when (< least (- best 0.04d0)) (kn-note "Die Naht steht stellenweise ueber eine Flaechenkante ueber."))
    (dotimes (i n) (setf (aref starts i) nil (aref ends i) nil))
    (unless closed
      (unless (fourth chain) (setf (aref starts 0) (kn-beside-end (first segs) f0 a nil)))
      (unless (fifth chain) (setf (aref ends (1- n)) (kn-beside-end (nth (1- n) segs) f0 a t))))
    (dotimes (i n)
      (let ((jt (nth i joints)) (k (mod (1+ i) n)))
        (when (and jt (or closed (< i (1- n))) (eq (first jt) :corner))
          (let ((tri (kn-beside-corner (second jt) (kn-end (nth i segs)) (kn-start (nth k segs)) a)))
            (setf (aref ends i) tri (aref starts k) tri)))))
    (dotimes (i n)
      (let* ((seg (nth i segs)) (jt (and (or closed (< i (1- n))) (nth i joints))) (sa (kn-start seg)) (sb (kn-end seg))
             (na (kn-beside-triangle sa a)) (nb (kn-beside-triangle sb a))
             (ta (or (aref starts i) na)) (tb (or (aref ends i) nb)))
        (when (and (eq (kn-kind seg) :arc) (or (aref starts i) (aref ends i))) (setq seg (kn-as-free seg)))
        (setq groups
          (kn-add-group groups t
            (case (kn-kind seg)
              ;; Sehr kurzes Stueck zwischen zwei Ecken: ohne Gehrung.
              (:line (or (kn-line-pieces ta tb (kn-t sa)) (kn-line-pieces na nb (kn-t sa))))
              (:arc (let ((arc (kn-arc seg)))
                      (list (list :turn (kn-clip-turn ta (first arc) (second arc)) (first arc) (second arc)
                                  (if (and closed (= n 1)) (* 2.0d0 pi) (third arc))))))
              (t (kn-free-pieces (mapcar (lambda (s) (kn-beside-triangle s a)) (kn-sections seg)) ta tb (kn-t sa) (kn-t sb))))))
        (when (and jt (eq (first jt) :bridge))
          (setq groups (kn-add-group groups nil
                         (kn-line-pieces nb (kn-beside-triangle (kn-start (nth (mod (1+ i) n) segs)) a) (kn-t sb)))))))
    (list groups nil nil)))

;; V-Naht samt Fase: Vierter Wert = (Bleche Nut). Die Nut hat dieselben Flanken
;; wie die Naht, steht aber ueber die Blechoberflaeche hinaus.
(defun kn-plan-flush (chain f0 a)
  (let ((plan (let ((*kn-raise* (and *kn-bead* :bead))) (kn-plan-beside chain f0 a))))
    (if (and plan *kn-bevel*)
        (append plan
          (list (list (remove-duplicates (cons (second f0) (mapcar (lambda (s) (second (kn-seg-face s))) (first chain))) :test #'equal)
                      ;; Die Nut hat keine Raupen.
                      (let ((*kn-raise* 0.5d0))
                        (list (mapcar (lambda (g) (list (first g) nil)) (first (kn-plan-beside chain f0 a))))))))
      plan)))

;; ----------------------------------------------------------------------
;; Naht am Radius: Eine Rundung liegt an einer Ebene oder an einer anderen
;; Rundung an, dazwischen laeuft ein Spalt keilfoermig zu (Blech auf Rohr oder
;; Biegeradius, Rohrende an einem Rohr mit gleicher Breite).
;; Querschnitt wie oben, aber: Wurzel = Beruehrlinie, beide Schenkelrichtungen
;; zeigen aus dem Spalt heraus; Index 8 = (:flare Radius0 Radius1 Anfang Ende0
;; Ende1), Index 9 = Versatz in Nahtrichtung je mm Abstand am schraegen Ende.
;; ----------------------------------------------------------------------
;; Beruehrlinie zweier Flaechen: (Punkt-auf-F0 Richtung-zu-F1 Spalt Achse)
(defun kn-touch (f0 f1)
  (let* ((c0 (kn-cylinder-p f0)) (c1 (kn-cylinder-p f1)) (cyl (cond (c1 f1) (c0 f0) (t nil))) (plane (if c1 f0 f1))
         (u (and cyl (fifth cyl))) (n nil) (gap nil) (p nil))
    (cond
      ((and c0 c1)
       (when (> (abs (kn-dot u (fifth f0))) 0.99999d0)
         (let ((w (kn-across (kn-sub (fourth f1) (fourth f0)) u)))
           (setq n (kn-unit w) gap (- (kn-len w) (sixth f0) (sixth f1)) p (and n (kn-go (fourth f0) n (sixth f0)))))))
      ((and cyl (kn-plane-p plane) (< (abs (kn-dot u (fifth plane))) 0.003d0))
       (let ((h (kn-dot (kn-sub (fourth cyl) (fourth plane)) (fifth plane))))
         (setq gap (- h (sixth cyl)) n (kn-mul (fifth plane) (if c1 1.0d0 -1.0d0))
               p (if c1 (kn-go (fourth cyl) (fifth plane) (- h)) (kn-go (fourth cyl) n (sixth cyl)))))))
    (when (and n p (<= -0.05d0 gap *kn-max-gap*)) (list p n gap u))))

;; Abstand einer Rundung von ihrer Tangente
(defun kn-sag (r d) (if r (- r (sqrt (max 0.0d0 (- (* r r) (* d d))))) 0.0d0))
;; Winkel der Sehne L zur Tangente
(defun kn-chord-angle (r l) (if r (asin (min 0.708d0 (/ l (* 2.0d0 r)))) 0.0d0))

;; Schenkel, bei dem die Naht so viel Querschnitt hat wie eine Kehlnaht mit A
(defun kn-flare-leg (a ra rb)
  (let* ((r (min (or ra 1.0d9) (or rb 1.0d9))) (lo 0.0d0) (hi (* 1.414d0 r)))
    (labels ((kn-area (l) (* 0.5d0 l l (sin (+ (kn-chord-angle ra l) (kn-chord-angle rb l))))))
      (if (< (kn-area hi) (* a a)) hi
        (progn
          (dotimes (i 40) (let ((m (/ (+ lo hi) 2.0d0))) (if (< (kn-area m) (* a a)) (setq lo m) (setq hi m))))
          hi)))))

;; Tatsaechlicher Schenkel: mindestens etwas ueber den Anfang hinaus, hoechstens
;; bis zum Ende beider Flaechen.
(defun kn-flare-size (s a)
  (let* ((d (cdr (nth 8 s))) (ra (nth 0 d)) (rb (nth 1 d)) (l (max (kn-flare-leg a ra rb) (+ (nth 2 d) (* 0.8d0 a)))))
    (labels ((kn-fits (x) (and (<= (* x (cos (kn-chord-angle ra x))) (nth 3 d)) (<= (* x (cos (kn-chord-angle rb x))) (nth 4 d))
                               (<= x (* 1.414d0 (min (or ra 1.0d9) (or rb 1.0d9)))))))
      (if (kn-fits l) l
        (let ((lo 0.0d0) (hi l))
          (dotimes (i 30) (let ((m (/ (+ lo hi) 2.0d0))) (if (kn-fits m) (setq lo m) (setq hi m))))
          lo)))))

;; Dreieck (Spitze Punkt0 Punkt1). Die Spitze liegt nicht genau an der
;; Beruehrlinie, damit kein hauchduenner Rand entsteht. An Rundungen reicht das
;; Dreieck etwas ins Bauteil, das spaeter abgezogen wird.
(defun kn-flare-triangle (s a)
  (let* ((d (cdr (nth 8 s))) (ra (nth 0 d)) (rb (nth 1 d)) (l (kn-flare-size s a)) (from (max (nth 2 d) (* 0.25d0 l)))
         (wa (kn-chord-angle ra l)) (wb (kn-chord-angle rb l)) (gap (kn-gap s)) (slope (or (nth 9 s) 0.0d0)))
    (labels ((kn-at (o h) (kn-go (kn-go (kn-go (kn-root s) (kn-r0 s) o) (kn-n0 s) h) (kn-t s) (* o slope))))
      (when (> (- (* l (min (cos wa) (cos wb))) from) 0.3d0)
        (let* ((p (kn-at (* l (cos wa)) (- (* l (sin wa))))) (q (kn-at (* l (cos wb)) (+ gap (* l (sin wb))))) (dir (kn-unit (kn-sub q p))))
          (list (kn-at from (cond ((null ra) 0.0d0) ((null rb) gap) (t (* 0.5d0 gap))))
                (if ra (kn-go p dir -0.15d0) p) (if rb (kn-go q dir 0.15d0) q)))))))

;; Spalt FR = (Punkt Richtung Spalt Achse Radius0 Radius1 F0 F1). Eine Stelle hat
;; die Lage W entlang der Achse und den Abstand D von der Beruehrlinie in Richtung X.
(defun kn-wedge-pnt (fr k w d x)
  (let* ((r (nth (+ 4 k) fr)) (o (if r (min d (* 0.999d0 r)) d)) (h (kn-sag r o)))
    (kn-go (kn-go (kn-go (first fr) (fourth fr) w) x o) (second fr) (if (= k 0) (- h) (+ (third fr) h)))))
(defun kn-wedge-on-p (fr k w d x) (kn-on-face-p (nth (+ 6 k) fr) (kn-wedge-pnt fr k w d x) *kn-on-tol*))
(defun kn-wedge-p (fr w d x) (and (kn-wedge-on-p fr 0 w d x) (kn-wedge-on-p fr 1 w d x)))
(defun kn-wedge-mid (fr w d x) (kn-mix (kn-wedge-pnt fr 0 w d x) (kn-wedge-pnt fr 1 w d x) 0.5d0))

;; Grenze zwischen GOOD (TEST gilt) und BAD
(defun kn-refine (good bad test)
  (dotimes (i 14) (let ((m (/ (+ good bad) 2.0d0))) (if (funcall test m) (setq good m) (setq bad m))))
  good)

;; Bereich quer zur Naht, in dem beide Flaechen da sind: (Anfang Ende0 Ende1)
(defun kn-wedge-range (fr w x reach)
  (let ((from nil) (last nil) (step (/ reach 16.0d0)))
    (dotimes (i 17)
      (unless from
        (let ((d (max 0.02d0 (* i step)))) (if (kn-wedge-p fr w d x) (setq from d) (setq last d)))))
    (when from
      (labels ((kn-stop (k)
                 (let ((d from) (bad nil) (test (lambda (d) (kn-wedge-on-p fr k w d x))))
                   (loop while (and (null bad) (< d reach)) do
                     (let ((next (min reach (+ d step)))) (if (funcall test next) (setq d next) (setq bad next))))
                   (if bad (kn-refine d bad test) 1.0d9))))
        (list (if last (kn-refine from last (lambda (d) (kn-wedge-p fr w d x))) 0.0d0) (kn-stop 0) (kn-stop 1))))))

;; Ende W des Spalts, auch wenn es schraeg ist: (Lage an der Beruehrlinie, Versatz
;; je mm Abstand). FROM und ROOM = Bereich quer zur Naht.
(defun kn-wedge-tail (fr w sign x from room reach len)
  (let* ((o1 (+ from (* 0.1d0 room))) (o2 (+ from (* 0.9d0 room))))
    (labels ((kn-stop (o)
               (let ((in (- w (* sign (min (* 1.2d0 reach) (* 0.45d0 len))))) (ex (+ w (* sign 1.2d0 reach))))
                 (and (kn-wedge-p fr in o x) (not (kn-wedge-p fr ex o x))
                      (kn-refine in ex (lambda (v) (kn-wedge-p fr v o x)))))))
      (let* ((e1 (kn-stop o1)) (e2 (kn-stop o2)) (k (if (and e1 e2) (/ (- e2 e1) (- o2 o1)) 9.0d0)))
        (cond ((>= (abs k) 3.0d0) (list w 0.0d0))
              ((< (abs k) 0.002d0) (list e1 0.0d0))
              (t (list (- e1 (* k o1)) k)))))))

;; Nahtstuecke auf der Seite X der Beruehrlinie zwischen den Lagen LO und HI
(defun kn-wedge-side (fr x lo hi)
  (let* ((n (second fr)) (gap (third fr)) (u (fourth fr)) (ra (nth 4 fr)) (rb (nth 5 fr)) (f0 (nth 6 fr)) (f1 (nth 7 fr))
         (r (min (or ra 1.0d9) (or rb 1.0d9))) (most (max *kn-max-gap* (* 0.2d0 r)))
         (reach (min (* 1.5d0 r) (max (* 1.3d0 (kn-flare-leg *kn-a* ra rb)) (* 1.2d0 (sqrt (* 2.0d0 r most))))))
         (best nil) (wide 0.0d0) (room 0.0d0) (len (- hi lo)) (dir (kn-cross n x)) (way (kn-dot dir u)) (out nil))
    ;; Stelle suchen, an der beide Flaechen am weitesten nach aussen reichen.
    (dolist (f '(0.5d0 0.25d0 0.75d0 0.08d0 0.92d0))
      (let* ((c (kn-wedge-range fr (+ lo (* f len)) x reach)) (z (if c (min (second c) (third c) reach) 0.0d0)))
        (when (and c (> z (+ wide 0.01d0)) (> (- z (first c)) 0.3d0) (<= (+ gap (kn-sag ra (first c)) (kn-sag rb (first c))) most))
          (setq best c wide z room (- z (first c))))))
    (when best
      (let* ((from (first best)) (mid (+ from (* 0.5d0 room))) (data (list :flare ra rb from (second best) (third best))))
        (labels ((kn-sec (w slope)
                   (list (kn-go (first fr) u w) n (kn-mul n -1.0d0) dir x x 0.0d0 (max 0.0d0 gap) data slope))
                 (kn-at (f) (+ lo (* f len)))
                 (kn-filled-p (w)
                   ;; Liegt dort schon Material der beiden Teile, ist es kein Spalt.
                   (let ((q (kn-wedge-mid fr w mid x))) (or (kn-inside-p (second f0) q) (kn-inside-p (second f1) q)))))
          (dolist (g (let ((*kn-zone* nil)) (kn-ranges (list (lambda (f) (list (kn-wedge-mid fr (kn-at f) mid x) u)) len :both
                                      (lambda (f ref)
                                        (and (kn-wedge-p fr (kn-at ref) mid x)
                                             (not (kn-in-others-p (kn-wedge-mid fr (kn-at ref) mid x) f0 f1))
                                             (kn-sec (kn-at f) nil))))
                                f0 f1)))
            (let* ((a (kn-at (first g))) (b (kn-at (second g))) (inside 0)
                   (ta (kn-wedge-tail fr a -1.0d0 x from room reach (- b a))) (tb (kn-wedge-tail fr b 1.0d0 x from room reach (- b a))))
              (dolist (f '(0.2d0 0.5d0 0.8d0)) (when (kn-filled-p (+ a (* f (- b a)))) (incf inside)))
              (when (and (< inside 2) (> (- (first tb) (first ta)) 0.5d0))
                (let* ((sa (kn-sec (first ta) (* way (second ta)))) (sb (kn-sec (first tb) (* way (second tb))))
                       (s0 (if (> way 0.0d0) sa sb)) (s1 (if (> way 0.0d0) sb sa)))
                  (push (list :line (list s0 s1) f1 nil
                              (lambda (n)
                                (let ((secs nil))
                                  (dotimes (i (1+ n))
                                    (push (cons (kn-mix (kn-root s0) (kn-root s1) (/ i (* 1.0d0 n))) (cdr s0)) secs))
                                  (reverse secs)))
                              (- (first tb) (first ta)))
                        out))))))))
    out))

;; Nahtstuecke am Radius zwischen F0 und F1, je Seite der Beruehrlinie
(defun kn-find-flares (f0 f1 edges0 edges1)
  (let ((touch (kn-touch f0 f1)) (lo -1.0d9) (hi 1.0d9))
    (when touch
      (let* ((p (first touch)) (n (second touch)) (u (fourth touch)) (na (kn-foot f0 p)) (nb (kn-foot f1 (kn-go p n (third touch))))
             (fr (append touch (list (and (kn-cylinder-p f0) (sixth f0)) (and (kn-cylinder-p f1) (sixth f1)) f0 f1))))
        ;; Nur an der Aussenseite einer Rundung.
        (when (and na nb (> (kn-dot (second na) n) 0.9d0) (< (kn-dot (second nb) n) -0.9d0))
          (dolist (edges (list edges0 edges1))
            (let ((ws nil))
              (dolist (e edges)
                (dolist (f '(0.0d0 0.25d0 0.5d0 0.75d0 1.0d0))
                  (push (kn-dot (kn-sub (first (funcall (first e) f)) p) u) ws)))
              (when ws (setq lo (max lo (apply #'min ws)) hi (min hi (apply #'max ws))))))
          (when (< 0.5d0 (- hi lo) 1.0d8)
            (let ((x (kn-unit (kn-cross n u))))
              (append (kn-wedge-side fr x lo hi) (kn-wedge-side fr (kn-mul x -1.0d0) lo hi)))))))))

;; Liegt P in einem anderen gewaehlten Bauteil?
(defun kn-in-others-p (p f0 f1)
  (some (lambda (path) (and (not (equal path (second f0))) (not (equal path (second f1))) (kn-inside-p path p))) *kn-parts*))

;; Oft ist die Rundung schlecht zu treffen, oder man waehlt die sichtbaren Seiten
;; daneben. Deshalb zaehlen auch die Nachbarflaechen der gewaehlten Flaechen.
(defun kn-flares-beside (f0 f1 edges0)
  (let ((out nil) (edges1 (kn-face-edges f1 :on1)))
    (labels ((kn-rim (face edges)
               ;; Kanten, die FACE wirklich begrenzen. Geprueft wird knapp daneben, genau
               ;; auf der Kante ist das Ergebnis nicht zuverlaessig.
               (remove-if-not
                 (lambda (e)
                   (let* ((x (funcall (first e) 0.45d0)) (foot (kn-foot face (first x))) (d (and foot (second x) (kn-unit (kn-cross (second x) (second foot))))))
                     (and d (some (lambda (k) (kn-on-face-p face (kn-go (first foot) d k) *kn-on-tol*)) '(0.05d0 -0.05d0)))))
                 edges))
             (kn-next (face rim)
               (cons (list face nil)
                     (let ((faces nil))
                       (dolist (sel (kn-select (second face) *sd-face-seltype*) faces)
                         (let ((g (kn-face-data sel)))
                           (unless (or (eq (third g) :other) (kn-same-surface-p g face))
                             (push (list (append g (list (list sel))) rim) faces)))))))
             (kn-shared (item)
               ;; Gemeinsame Kanten mit der gewaehlten Flaeche
               (kn-rim (first item)
                       (remove-if-not (lambda (e) (let* ((p (first (funcall (first e) 0.45d0))) (foot (kn-foot (first item) p)))
                                                    (and foot (< (kn-dist p (first foot)) 0.01d0))))
                                      (second item))))
             (kn-close-p (item shared seg)
               ;; Liegt die Naht an der Kante zur gewaehlten Flaeche?
               (or (null (second item))
                   (let* ((s (kn-start seg)) (tri (kn-flare-triangle s *kn-a*)) (r (min (or (second (nth 8 s)) 1.0d9) (or (third (nth 8 s)) 1.0d9)))
                          (p (kn-go (kn-mix (kn-root s) (kn-root (kn-end seg)) 0.5d0) (kn-r0 s) (* 0.7d0 r))))
                     (and tri
                          (some (lambda (e)
                                  (let ((rows nil))
                                    (dotimes (i 9) (push (list (first (funcall (first e) (/ i 8.0d0)))) rows))
                                    (< (first (kn-place rows p)) (+ (* 2.0d0 r) *kn-max-gap*))))
                                shared))))))
      (let ((items0 (kn-next f0 (kn-rim f0 edges0))) (items1 (kn-next f1 (kn-rim f1 edges1))))
        (dolist (x items0)
          (dolist (y items1)
            (when (and (or (second x) (second y)) (kn-touch (first x) (first y)))
              (let ((sx (and (second x) (kn-shared x))) (sy (and (second y) (kn-shared y))))
                (when (and (or sx (null (second x))) (or sy (null (second y))))
                  (dolist (seg (kn-find-flares (first x) (first y) (kn-face-edges (first x) :on0) (kn-face-edges (first y) :on1)))
                    ;; Kurze Reste in Rohrecken sind nicht gemeint.
                    (when (and (> (nth 5 seg) (* 1.2d0 *kn-a*)) (kn-close-p x sx seg) (kn-close-p y sy seg)) (push seg out))))))))))
    (reverse out)))

;; ----------------------------------------------------------------------
;; Ecknaht: Beide Flaechen enden an derselben Kante und laufen dahinter vom
;; Betrachter weg (Gehrung am Rohrrahmen). An Rohrradien und runden Rohren gilt das
;; fuer die ganze Gehrung, auch innen: Dort geht die Naht stufenlos von der
;; Kehlnaht in die V-Naht ueber.
;; Querschnitt wie bei der V-Naht, Index 8 = :ridge, Index 9 = beide Flaechen.
;; ----------------------------------------------------------------------
;; Richtung ins Material
(defun kn-inward (s) (kn-unit (kn-mul (kn-add (kn-n0 s) (kn-n1 s)) -1.0d0)))

(defun kn-ridge-section (curve f ref f0 f1)
  (let* ((e (funcall (first curve) f)) (er (funcall (first curve) ref)) (p (first er)) (b (and p (second er) (kn-foot f1 p))) (a (and b (kn-foot f0 p))))
    (when (and a (first e) (second e) (< (kn-dist (first b) p) 0.05d0) (< (kn-dist (first a) p) (+ 0.05d0 *kn-max-gap*))
               (> (kn-len (kn-add (second a) (second b))) 0.3d0))
      (labels ((kn-into (face q n gap-ok)
                 ;; Richtung, in der FACE an der Kante beginnt: (Richtung Spalt)
                 (let* ((d (kn-unit (kn-cross (second er) n))) (m (and d (kn-mul d -1.0d0))))
                   (when d
                     (let ((plus (kn-on-face-p face (kn-go q d *kn-eps*) *kn-on-tol*)) (minus (kn-on-face-p face (kn-go q m *kn-eps*) *kn-on-tol*)))
                       (cond ((and plus minus) nil)
                             (plus (list d 0.0d0))
                             (minus (list m 0.0d0))
                             (gap-ok (let ((x (kn-lead face q d *kn-on-tol*)) (y (kn-lead face q m *kn-on-tol*)))
                                       (cond ((and x (not y)) (list d x)) ((and y (not x)) (list m y)) (t nil))))
                             (t nil)))))))
        (let* ((i1 (kn-into f1 p (second b) nil)) (i0 (and i1 (kn-into f0 (first a) (second a) t))))
          (when i0
            (let* ((n0 (second a)) (n1 (second b)) (in (kn-unit (kn-mul (kn-add n0 n1) -1.0d0))) (r0 (first i0)) (r1 (first i1))
                   (side (kn-unit (kn-cross (second er) in))) (x0 (kn-dot r0 side)) (x1 (kn-dot r1 side))
                   (w (* 0.5d0 (+ (kn-angle r0 in) (kn-angle r1 in)))) (rim (kn-go (first a) r0 (second i0))) (gap (kn-dist p rim)))
              ;; Zu beiden Seiten je eine Flaeche. Zwischen Ebenen erst ab 155 Grad
              ;; Oeffnung, darunter gibt es dort eine Kehlnaht.
              (when (and (< (* x0 x1) -0.01d0) (<= gap *kn-max-gap*) (< (kn-rad 15.0d0) w)
                         (< w (- pi (kn-rad (* 0.5d0 (if (and (kn-plane-p f0) (kn-plane-p f1)) *kn-max-angle* *kn-min-angle*)))))
                         (< gap (* 1.4d0 *kn-a*)))
                (let ((deep (kn-go (kn-mix p rim 0.5d0) in (* 0.4d0 (min 1.5d0 *kn-a*)))) (l (+ 0.12d0 (* 0.5d0 gap))))
                  (when (and (kn-inside-p (second f0) (kn-go deep side (if (> x0 0.0d0) l (- l))))
                             (kn-inside-p (second f1) (kn-go deep side (if (> x1 0.0d0) l (- l))))
                             (not (kn-in-others-p (kn-go p in -0.1d0) f0 f1)))
                    ;; Dieselben Richtungen am eigentlichen Punkt
                    (let* ((q1 (kn-foot f1 (first e))) (q0 (kn-foot f0 (first e))))
                      (when (and q0 q1)
                        (labels ((kn-like (n r) (let ((d (kn-unit (kn-cross (second e) n)))) (if (< (kn-dot d r) 0.0d0) (kn-mul d -1.0d0) d))))
                          (let* ((v0 (kn-like (second q0) r0)) (v1 (kn-like (second q1) r1)) (mid (kn-unit (kn-add (second q0) (second q1)))) (dir (kn-unit (kn-cross mid v1)))
                                 (m (kn-mix (kn-go (first q0) v0 (second i0)) (first q1) 0.5d0)))
                            (list m (second q0) (second q1) dir v0 v1 (* 2.0d0 (- pi w)) gap :ridge (list f0 f1))))))))))))))))

;; Ecknahtstuecke zwischen F0 und F1, Verlauf = Kanten von F1 an F0
(defun kn-find-ridges (f0 f1)
  (let ((out nil))
    (dolist (c (kn-face-edges f1 :on1))
      (when (every (lambda (f) (let* ((p (first (funcall (first c) f))) (q (and p (kn-foot f0 p))))
                                 (and q (< (kn-dist p (first q)) (+ 0.05d0 *kn-max-gap*)))))
                   '(0.2d0 0.5d0 0.8d0))
        (let ((curve (list (first c) (second c) :on1 nil)))
          (setf (nth 3 curve) (lambda (f ref) (kn-ridge-section curve f ref f0 f1)))
          (when (some (lambda (f) (kn-ridge-section curve f f f0 f1)) '(0.5d0 0.3d0 0.7d0 0.1d0 0.9d0))
            (dolist (r (kn-ranges curve f0 f1))
              (let ((seg (kn-segment curve r f0 f1)))
                (when (and seg (not (kn-covered-p seg out))) (push seg out))))))))
    (reverse out)))

;; Punkte (Spitze Punkt0 Mitte Punkt1). Die Naht ist ueberall a dick: bei 180 Grad
;; ganz im Material (V-Naht), bei 90 Grad ganz davor (Kehlnaht). Aussen um eine Ecke
;; schliesst sie buendig mit beiden Flaechen ab.
(defun kn-ridge-points (s a)
  (let* ((in (kn-inward s)) (m (kn-root s)) (w (* 0.5d0 (+ (kn-angle (kn-r0 s) in) (kn-angle (kn-r1 s) in)))) (out (< w (* 0.5d0 pi)))
         (l (if out (/ a (+ (sin w) (cos w))) (/ a (max (sin w) (- (cos w)))))) (p (kn-go m (kn-r0 s) l)) (q (kn-go m (kn-r1 s) l)))
    (labels ((kn-down (face x) (let ((f (and face (not (kn-plane-p face)) (kn-foot face x)))) (if f (first f) x))))
      (setq p (kn-down (first (nth 9 s)) p) q (kn-down (second (nth 9 s)) q)))
    (list (kn-go m in (if out a (max 0.0d0 (+ a (* l (cos w)))))) p (if out m (kn-mix p q 0.5d0)) q)))

;; Anteil von a, der im Material Platz hat
(defun kn-ridge-fit (s a f0 f1)
  (let* ((in (kn-inward s)) (best 0.0d0) (l (+ 0.1d0 (* 0.5d0 (kn-gap s)))) (side (kn-unit (kn-cross (kn-t s) in))) (z (if (> (kn-dot (kn-r1 s) side) 0.0d0) l (- l))))
    (dotimes (i 20)
      (when (= best 0.0d0)
        (let* ((k (- 1.0d0 (* 0.05d0 i))) (pts (kn-ridge-points s (* k a 0.999d0))) (deep (kn-mix (first pts) (kn-root s) 0.02d0)))
          (when (and (or (< (kn-dist deep (kn-root s)) (+ l 0.3d0))
                         (and (kn-inside-p (second f1) (kn-go deep side z)) (kn-inside-p (second f0) (kn-go deep side (- z)))))
                     (kn-on-face-p f0 (second pts) (* 0.5d0 a)) (kn-on-face-p f1 (fourth pts) (* 0.5d0 a)))
            (setq best k)))))
    best))

;; Koerper eines Ecknahtstuecks. Mit GROOVE nur die Nut dafuer, die ueber die
;; Oberflaeche hinausragt.
(defun kn-ridge-pieces (seg a groove)
  (let* ((secs (kn-sections seg)) (part 1.0d0) (arc (kn-arc seg)) (rows nil) (out nil))
    ;; In einer engen Rundung kleiner werden, damit kein Punkt rueckwaerts laeuft.
    (when (eq (kn-kind seg) :free)
      (let ((items secs))
        (loop while (cdr items) do
          (let* ((x (first items)) (y (second items)) (d (kn-sub (kn-root y) (kn-root x))) (dd (kn-dot d d)))
            (mapc (lambda (p q) (let ((f (kn-dot (kn-sub q p) d)))
                                  (when (and (> dd 0.0d0) (< f (* 0.1d0 dd))) (setq part (min part (/ (* 0.9d0 dd) (- dd f)))))))
                  (kn-ridge-points x a) (kn-ridge-points y a)))
          (setq items (cdr items))))
      (when (< part 0.9d0) (kn-note "In einer engen Rundung ist die Naht kleiner ausgefuehrt.")))
    (setq rows
      (mapcar (lambda (s)
                (let* ((pts (kn-ridge-points s (* a part))) (tip (first pts)))
                  (if (null groove) (list (list tip (second pts) (third pts)) (list tip (third pts) (fourth pts)))
                    (let* ((h (- (kn-dot (kn-sub (second pts) tip) (kn-inward s)))) (k (/ (+ 0.5d0 (max h (* a part))) h)))
                      (list (list tip (kn-mix tip (second pts) k) (kn-mix tip (fourth pts) k)))))))
              secs))
    (dotimes (i (length (first rows)))
      (let ((tris (mapcar (lambda (r) (nth i r)) rows)))
        (dolist (piece (case (kn-kind seg)
                         (:line (kn-line-pieces (first tris) (second tris) (kn-t (first secs))))
                         (:arc (list (list :turn (kn-clip-turn (first tris) (first arc) (second arc)) (first arc) (second arc) (third arc))))
                         (t (kn-free-pieces tris (first tris) (first (last tris)) (kn-t (first secs)) (kn-t (first (last secs)))))))
          (push piece out))))
    (reverse out)))

;; Verbindung zweier Stuecke derselben Nahtform
(defun kn-link-groove (a b f0)
  (let ((ea (kn-end a)) (sb (kn-start b)))
    (when (and (eq (eq (nth 8 ea) :ridge) (eq (nth 8 sb) :ridge)) (> (kn-dot (kn-n0 ea) (kn-n0 sb)) 0.9d0)) (kn-beside-joint a b f0))))

;; Ein Zug aus Naehten am Radius oder aus Ecknaehten: Aufbau wie bei KN-PLAN-FLUSH
(defun kn-plan-groove (chain f0 a)
  (let* ((segs (first chain)) (n (length segs)) (groups nil) (cuts nil) (tools nil) (small nil) (ditch nil)
         (ridge (eq (nth 8 (kn-start (first segs))) :ridge)) (fit 0.0d0))
    (when ridge
      (dolist (seg segs)
        (dolist (s (butlast (cdr (funcall (nth 4 seg) 4)))) (setq fit (max fit (kn-ridge-fit s a f0 (kn-seg-face seg))))))
      (when (< fit 0.15d0) (kn-note "An einer Stelle ist auf den Flaechen kein Platz fuer eine Naht.") (return-from kn-plan-groove nil))
      (when (< fit 0.999d0) (setq a (* a fit)) (kn-note (format nil "Zu wenig Platz (Blech zu duenn): Ecknaht mit ~,2F mm Tiefe erzeugt." a))))
    (dotimes (i n)
      (let* ((seg (nth i segs)) (sa (kn-start seg)) (sb (kn-end seg)))
        (if ridge
            (progn
              (setq groups (kn-add-group groups nil (kn-ridge-pieces seg a nil)))
              (when *kn-bevel* (setq ditch (kn-add-group ditch nil (kn-ridge-pieces seg a t)))))
          (let* ((data (cdr (nth 8 sa))) (l (kn-flare-size sa a)) (base (kn-seg-face seg)) (faces (list f0 base)))
            ;; Angeschnittene Stuecke einer unterbrochenen Naht enden gerade.
            (when (and (= i 0) (fourth chain)) (setq sa (append (subseq sa 0 9) (list 0.0d0))))
            (when (and (= i (1- n)) (fifth chain)) (setq sb (append (subseq sb 0 9) (list 0.0d0))))
            (let* ((ta (kn-flare-triangle sa a)) (tb (kn-flare-triangle sb a)))
              (if (null (and ta tb)) (kn-note "An einer Stelle ist auf den Flaechen kein Platz fuer eine Naht.")
                (progn
                  (setq groups (kn-add-group groups t (kn-line-pieces ta tb (kn-t sa))))
                  (when (< l (* 0.93d0 (kn-flare-leg a (nth 0 data) (nth 1 data))))
                    (setq small (max (or small 0.0d0) (sqrt (* 0.5d0 l l (sin (+ (kn-chord-angle (nth 0 data) l) (kn-chord-angle (nth 1 data) l))))))))
                  ;; Rundung abziehen: das Bauteil selbst, bei duenner Wand ein voller Zylinder.
                  (mapc (lambda (face r sign)
                          (when r
                            (let* ((w (kn-chord-angle r l)) (h (* r (- 1.0d0 (cos w)))) (p (kn-mix (kn-root sa) (kn-root sb) 0.5d0))
                                   (c (kn-go (if (> sign 0.0d0) (kn-go p (kn-n0 sa) (kn-gap sa)) p) (kn-n0 sa) (* sign r)))
                                   (deep (kn-add c (kn-add (kn-mul (kn-r0 sa) (* (- r h 0.1d0) (sin w))) (kn-mul (kn-n0 sa) (* (- sign) (- r h 0.1d0) (cos w)))))))
                              (if (kn-inside-p (second face) deep) (pushnew (second face) cuts :test #'equal)
                                (let* ((u (kn-t sa)) (z (+ (* 0.5d0 (kn-dist (kn-root sa) (kn-root sb))) (* 4.0d0 l))) (x (kn-r0 sa)) (lo (kn-go c u (- z))) (hi (kn-go c u z)))
                                  (push (list :turn (list lo (kn-go lo x r) (kn-go hi x r) hi) c u (* 2.0d0 pi)) tools))))))
                        faces (list (nth 0 data) (nth 1 data)) '(-1.0d0 1.0d0)))))))))
    (when small (kn-note (format nil "Am Radius ist nur Platz fuer eine kleinere Naht (entspricht a = ~,2F mm)." small)))
    (when groups
      (append (list groups cuts tools)
              (when ditch (list (list (remove-duplicates (cons (second f0) (mapcar (lambda (s) (second (kn-seg-face s))) segs)) :test #'equal) (list ditch))))))))

;; ----------------------------------------------------------------------
;; Realistische Darstellung: Raupen als flache Schuppen mit bogenfoermiger Kante.
;; Jede Schuppe entsteht durch Abziehen eines flachen Drehkoerpers, dessen Achse
;; senkrecht auf der Sichtflaeche der Naht steht.
;; ----------------------------------------------------------------------
(defparameter *kn-bead-max* 150)       ; hoechstens so viele Schuppen je Aufruf
(defparameter *kn-bead-pitch* 1.4d0)   ; Abstand der Boegen / Breite der Naht
(defparameter *kn-bead-radius* 0.6d0)  ; Radius der Boegen / Breite der Naht

;; Drehkoerper fuer einen Bogen in der Mitte von TRI. DIR = Nahtrichtung, SLOPE =
;; Laenge, auf der die Schuppe wieder bis zur Sichtflaeche ansteigt.
(defun kn-scale-tool (tri dir slope)
  (let* ((across (kn-across (kn-sub (third tri) (second tri)) dir)) (side (kn-unit across)) (r (* *kn-bead-radius* (kn-len across)))
         (mid (kn-mix (second tri) (third tri) 0.5d0)) (up (and side (kn-cross side dir))))
    (when up
      (when (< (kn-dot up (kn-sub mid (first tri))) 0.0d0) (setq up (kn-mul up -1.0d0)))
      (let* ((d (* 0.1d0 (kn-dot up (kn-sub mid (first tri))))) (c (kn-go mid dir (- r))) (w (kn-rad 75.0d0))
             (x (kn-sub (kn-mul dir (cos w)) (kn-mul (kn-cross up dir) (sin w)))) (p (kn-go c x r)))
        (when (> d 0.001d0)
          (list :turn (list (kn-go p up (- d)) (kn-go p up (* 2.0d0 d)) (kn-go (kn-go p x (* 3.0d0 slope)) up (* 2.0d0 d)))
                c up (* 2.0d0 w)))))))

;; Schuppen fuer die Koerper eines Nahtstuecks. STRETCH vergroessert den Abstand.
(defun kn-scales (pieces stretch)
  (let* ((one (first pieces)) (tri (second one)) (rho nil) (len 0.0d0) (skip-a 0.0d0) (skip-b 0.0d0) (width 0.0d0) (at nil)
         (turn (eq (first one) :turn)) (closed nil) (out nil))
    (labels ((kn-mid (x) (kn-mix (second x) (third x) 0.5d0))
             (kn-dir (p) (kn-unit (kn-sub (kn-mid (third p)) (kn-mid (second p)))))
             (kn-width (x dir) (kn-len (kn-across (kn-sub (third x) (second x)) dir)))
             (kn-slant (x dir) (* 0.5d0 (abs (kn-dot (kn-sub (third x) (second x)) dir))))
             (kn-turn-dir (x) (kn-unit (kn-cross (fourth one) (kn-sub (kn-mid x) (third one))))))
      (cond
        ((and turn (fourth tri)) (return-from kn-scales nil))
        (turn
         (let ((c (third one)) (axis (fourth one)))
           (unless (kn-turn-dir tri) (return-from kn-scales nil))
           (setq width (kn-width tri (kn-turn-dir tri)) closed (> (fifth one) (- (* 2.0d0 pi) 0.001d0))
                 rho (apply #'min (mapcar (lambda (p) (kn-len (kn-across (kn-sub p c) axis))) (cdr tri)))
                 len (* (fifth one) (kn-len (kn-across (kn-sub (kn-mid tri) c) axis)))
                 at (lambda (f) (let ((x (mapcar (lambda (p) (kn-rotate-pnt p c axis (* f (fifth one)))) tri))) (list x (kn-turn-dir x)))))))
        (t
         (unless (every #'kn-dir pieces) (return-from kn-scales nil))
         (let ((before nil) (end (first (last pieces))))
           (dolist (p pieces)
             (let ((l (kn-dist (kn-mid (second p)) (kn-mid (third p)))))
               (when before
                 (let ((w (kn-angle (kn-dir before) (kn-dir p))))
                   (when (> w 0.0001d0) (setq rho (min (or rho 1.0d9) (/ l w))))))
               (incf len l) (setq before p width (max width (kn-width (second p) (kn-dir p))))))
           (setq skip-a (kn-slant tri (kn-dir one)) skip-b (kn-slant (third end) (kn-dir end))
                 at (lambda (f)
                      (let ((left (* f len)) (items pieces) (hit nil))
                        (loop while (null hit) do
                          (let ((l (kn-dist (kn-mid (second (first items))) (kn-mid (third (first items))))))
                            (if (or (<= left l) (null (cdr items))) (setq hit (list (first items) (min 1.0d0 (/ left l))))
                              (setq left (- left l) items (cdr items)))))
                        (list (mapcar (lambda (p q) (kn-mix p q (second hit))) (second (first hit)) (third (first hit)))
                              (kn-dir (first hit)))))))))
      (let* ((free (- len skip-a skip-b)) (n (max 1 (round (/ free (* *kn-bead-pitch* stretch (max width 0.001d0)))))) (pitch (/ free n))
             (slope (if rho (min pitch (* 0.6d0 (sqrt (* 0.05d0 width rho)))) pitch)))
        ;; Kurze Stuecke und enge Rundungen bleiben glatt.
        (when (and (> width 0.1d0) (> free (* 0.8d0 width)) (or (null rho) (> rho (* 0.8d0 width))))
          (dotimes (i n)
            (let* ((x (+ skip-a (* pitch (+ i 0.5d0)) (if closed 0.0d0 (min (* 0.2d0 pitch) (* 0.13d0 width))))) (s (funcall at (/ x len)))
                   (tool (kn-scale-tool (first s) (second s) slope)))
              (when tool (push tool out)))))))
    (reverse out)))

;; Plaene mit den Schuppen ergaenzen. Sehr lange Naehte bekommen groessere Abstaende.
(defun kn-add-scales (plans)
  (labels ((kn-fill (stretch)
             (mapcar (lambda (plan)
                       (cons (mapcar (lambda (g) (list (first g) (and *kn-bead* (second g) (kn-scales (first g) stretch)))) (first plan))
                             (cdr plan)))
                     plans))
           (kn-count (rows)
             (let ((n 0)) (dolist (plan rows n) (dolist (g (first plan)) (incf n (length (second g))))))))
    (let* ((out (kn-fill 1.0d0)) (n (kn-count out)))
      (if (> n *kn-bead-max*) (kn-fill (/ n (* 1.0d0 *kn-bead-max*))) out))))

;; ----------------------------------------------------------------------
;; Modellieren
;; ----------------------------------------------------------------------
;; Creo-Befehl ausfuehren; bei Fehler Text merken und NIL liefern.
(defmacro kn-do (form)
  `(sd-call-cmds ,form :success t
     :failure (progn (setq *kn-error* (sd-inq-error-obj :message)) nil)))

(defun kn-solid-p (path)
  (let ((obj (sd-pathname-to-obj path)))
    (and obj (sd-inq-part-p obj) (not (sd-inq-empty-part-p obj)))))

(defun kn-delete (path)
  (when (and path (sd-pathname-to-obj path))
    (unless (kn-do (delete_3d path))
      (kn-note (format nil "Hilfselement ~A konnte nicht geloescht werden. Bitte von Hand loeschen." path)))))

(defun kn-child (owner name)
  (if (equal owner "/") (concatenate 'string "/" name) (concatenate 'string owner "/" name)))

(defun kn-parent (path) (sd-pathlist-to-pathname (butlast (sd-pathname-to-pathlist path))))

;; Freier Name im Ziel: Schweissnaht_1, Schweissnaht_2, ...
(defun kn-new-name (owner)
  (let ((i 1))
    (loop while (sd-pathname-to-obj (kn-child owner (format nil "Schweissnaht_~D" i))) do (incf i))
    (format nil "Schweissnaht_~D" i)))

;; Dreieck auf neuer Arbeitsebene im Arbeitsebenensatz; liefert den Match-Vertex.
(defun kn-loft-profile (tri dir owner)
  (let* ((o (first tri)) (x (kn-unit (kn-sub (second tri) o)))
         (n (and x (kn-unit (kn-cross x (kn-sub (third tri) o))))) (y nil) (pts nil) (v nil))
    (when n
      (when (< (kn-dot n dir) 0.0d0) (setq n (kn-mul n -1.0d0)))
      (setq y (kn-cross n x)
            pts (mapcar (lambda (p) (let ((d (kn-sub p o))) (make-gpnt2d :x (kn-dot d x) :y (kn-dot d y)))) tri))
      (when (kn-do (progn (create_workplane :new :owner owner :pt_dir :origin o :normal n :u_dir x)
                          (polygon (first pts) (second pts) (third pts) :close)))
        (setq v (first (sd-call-cmds (get_selection :focus_type *sd-match-vertex-2d-seltype* :curr_wp_only
                                                    :select (first pts))
                                     :failure nil)))
        (and v (sel_item-p v) v)))))

(defun kn-make-loft (ta tb path)
  (let* ((name (sd-gen-obj-basename :wpset :prefix "KN_Loft")) (wpset (concatenate 'string "/" name))
         (dir (kn-unit (kn-sub (kn-mul (kn-add (first tb) (kn-add (second tb) (third tb))) (/ 1.0d0 3.0d0))
                               (kn-mul (kn-add (first ta) (kn-add (second ta) (third ta))) (/ 1.0d0 3.0d0)))))
         (va nil) (vb nil) (ok nil))
    (when dir
      (when (kn-do (create_wpset :name name))
        (setq va (kn-loft-profile ta dir wpset) vb (and va (kn-loft-profile tb dir wpset)))
        (setq ok (and va vb (kn-do (create_match_line va vb))
                      (kn-do (add_loft :part path :tool wpset :keep_tool :no)))))
      (unless ok (kn-delete wpset)))
    ok))

;; Gerades Stueck mit rechtwinkligen Enden: Dreieck extrudieren.
(defun kn-make-prism (tri len n owner name path)
  (let* ((o (first tri)) (x (kn-unit (kn-sub (second tri) o))) (y (kn-cross n x)) (wp nil) (ok nil)
         (pts (mapcar (lambda (p) (let ((d (kn-sub p o))) (make-gpnt2d :x (kn-dot d x) :y (kn-dot d y)))) tri)))
    (setq ok (kn-do (progn
      (create_workplane :new :owner "/" :pt_dir :origin o :normal n :u_dir x)
      (setq wp (sd-inq-obj-pathname (sd-inq-curr-wp)))
      (polygon (first pts) (second pts) (third pts) :close)
      (create_part :owner owner :name name)
      (extrude :part path :wp wp :distance len))))
    (kn-delete wp)
    ok))

;; Profil um eine Achse drehen. U zeigt radial nach aussen, V entlang der Achse.
(defun kn-make-turn (tri center axis angle owner name path)
  (let* ((far (first (sort (copy-list tri)
                           (lambda (p q) (> (kn-len (kn-across (kn-sub p center) axis))
                                            (kn-len (kn-across (kn-sub q center) axis)))))))
         (x (kn-unit (kn-across (kn-sub far center) axis)))
         (n (and x (kn-cross x axis))) (wp nil) (ok nil)
         (pts (and x (mapcar (lambda (p)
                               (let* ((d (kn-sub p center)) (u (kn-dot d x)))
                                 (make-gpnt2d :x (if (< (abs u) 1.0d-6) 0.0d0 u) :y (kn-dot d axis))))
                             tri))))
    (when pts
      (setq ok (kn-do (progn
        (create_workplane :new :owner "/" :pt_dir :origin center :normal n :u_dir x)
        (setq wp (sd-inq-obj-pathname (sd-inq-curr-wp)))
        (if (fourth pts)
            (polygon (first pts) (second pts) (third pts) (fourth pts) :close)
          (polygon (first pts) (second pts) (third pts) :close))
        (create_part :owner owner :name name)
        (current_wp wp)
        (turn :part path :wp wp :axis :v :rotation_angle angle :keep_wp :yes))))
      (kn-delete wp))
    ok))

;; Ein Koerper; liefert den Teilepfad oder NIL und raeumt bei Fehlern auf.
(defun kn-make-piece (piece owner)
  (let* ((name (kn-new-name owner)) (path (kn-child owner name)) (ok nil))
    (setq ok
      (if (eq (first piece) :turn)
          (kn-make-turn (second piece) (third piece) (fourth piece) (fifth piece) owner name path)
        (let* ((ta (second piece)) (tb (third piece)) (shift (kn-sub (first tb) (first ta))) (dir (kn-unit shift))
               (plane (kn-unit (kn-cross (kn-sub (second ta) (first ta)) (kn-sub (third ta) (first ta))))))
          (if (and dir plane (> (abs (kn-dot dir plane)) 0.99999999d0)
                   (every (lambda (p q) (< (kn-dist (kn-add p shift) q) 0.0001d0)) ta tb))
              (kn-make-prism ta (kn-len shift) dir owner name path)
            (kn-make-loft ta tb path)))))
    (if (and ok (kn-solid-p path)) path
      (progn (kn-log (format nil "Schweissnaht V3_010: Nahtstueck nicht erzeugt (~A)." *kn-error*))
             (kn-delete path) nil))))

;; Bauteil von der Naht abziehen. Klappt das nicht, bleibt die Naht wie sie ist.
(defun kn-cut (path tool)
  (let ((cp (sd-set-model-checkpoint)))
    (or (and (kn-do (subtract_3d :blanks path :tools tool :keep_tool :yes))
             (kn-solid-p path) (kn-solid-p tool))
        (progn (when cp (sd-return-to-model-checkpoint cp))
               (kn-note "Die Naht konnte nicht genau an ein Bauteil angepasst werden. Bitte kontrollieren.")
               nil))))

;; Koerper vereinigen; liefert die Pfade der Teile, die uebrig bleiben.
(defun kn-unite (paths)
  (let ((main (first paths)) (extra nil))
    (dolist (p (cdr paths))
      (unless (or (kn-do (unite_3d :blank main :tools p :keep_tools :no)) (not (kn-solid-p p)))
        (push p extra)))
    (and main (cons main extra))))

;; Raupen in ein Nahtstueck praegen. Nach drei Fehlern bleibt der Rest glatt.
(defun kn-emboss (paths tools owner)
  (let ((bad 0))
    (setq paths (kn-unite paths))
    (dolist (tool tools paths)
      (when (< bad 3)
        (let ((cutter (kn-make-piece tool owner)) (ok nil))
          (when cutter
            (dolist (p paths)
              (when (kn-do (subtract_3d :blanks p :tools cutter :keep_tool :yes)) (setq ok t)))
            (kn-delete cutter))
          (unless ok
            (incf bad)
            (kn-note "Die Raupen konnten nicht ueberall dargestellt werden. Die Naht selbst ist vollstaendig.")))))))

;; Fase: die Nut von den Blechen abziehen.
(defun kn-bevel (paths plan owner)
  (let ((tools (kn-build plan owner)))
    (dolist (path paths)
      (let ((obj (sd-pathname-to-obj path)) (cp (sd-set-model-checkpoint)) (ok nil))
        (cond
          ((sd-inq-obj-contents-read-only-p obj)
           (kn-note (format nil "~A ist schreibgeschuetzt. Dort ist keine Fase." path)))
          (t
           (when (and (fboundp 'sd-inq-obj-shared-objects) (cdr (sd-inq-obj-shared-objects obj)))
             (kn-note (format nil "~A ist mehrfach verbaut. Die Fase gilt fuer alle Exemplare." path)))
           (dolist (tool tools)
             (when (kn-do (subtract_3d :blanks path :tools tool :keep_tool :yes)) (setq ok t)))
           (unless (and ok (kn-solid-p path))
             (when cp (sd-return-to-model-checkpoint cp))
             (kn-note (format nil "An ~A konnte keine Fase erstellt werden." path)))))))
    (dolist (tool tools) (kn-delete tool))))

(defun kn-build (plan owner)
  (let ((paths nil) (missing 0) (count 0) (main nil) (extra nil))
    (dolist (group (first plan))
      (let ((own nil))
        (dolist (piece (first group))
          (let ((path (kn-make-piece piece owner)))
            (incf count)
            (cond (path (push path own))
                  ;; Winzige Stuecke in engen Ecken fehlen nicht wirklich.
                  ((or (eq (first piece) :turn) (> (kn-dist (first (second piece)) (first (third piece))) (* 0.25d0 *kn-a*))) (incf missing)))))
        (setq own (reverse own))
        (when (and own (second group)) (setq own (kn-emboss own (second group) owner)))
        (setq paths (append paths own))))
    (setq paths (kn-unite paths) main (first paths) extra (cdr paths))
    (when main
      (dolist (tool (second plan))
        (dolist (p (cons main extra)) (kn-cut p tool)))
      (dolist (piece (third plan))
        (let ((tool (kn-make-piece piece owner)))
          (when tool
            (dolist (p (cons main extra)) (kn-cut p tool))
            (kn-delete tool)))))
    (when (and main (> missing 0))
      (kn-note (format nil "~D von ~D Nahtstuecken konnten nicht erzeugt werden." missing count)))
    (when extra
      (kn-note (format nil "Die Naht besteht aus ~D Teilen, weil sie sich nicht ganz vereinigen liess." (1+ (length extra)))))
    (and main (cons main extra))))

;; ----------------------------------------------------------------------
;; Ablage: Baugruppe der verschweissten Teile
;; ----------------------------------------------------------------------
(defun kn-assembly-above (pathlist)
  (loop while (cdr pathlist) do
    (let* ((path (sd-pathlist-to-pathname pathlist)) (obj (sd-pathname-to-obj path)))
      (when (and obj (sd-inq-assembly-p obj)) (return-from kn-assembly-above path))
      (setq pathlist (butlast pathlist))))
  nil)

(defun kn-owner (paths)
  (let* ((parents (mapcar (lambda (p) (butlast (sd-pathname-to-pathlist p))) paths)) (common (first parents)))
    (dolist (q (cdr parents))
      (setq common (loop for a in common for b in q while (equal a b) collect a)))
    (or (kn-assembly-above common)
        ;; Keine gemeinsame Baugruppe: die der Grundflaeche, sonst oberste Ebene.
        (let ((own (some #'kn-assembly-above parents)))
          (kn-note (format nil "Die Teile liegen in keiner gemeinsamen Baugruppe. Naht abgelegt in: ~A" (or own "/")))
          (or own "/")))))

;; Unterbaugruppe SN fuer alle Naehte dieser Baugruppe, bei der ersten Naht neu
;; angelegt. Geht das nicht, liegt die Naht direkt in der Baugruppe.
(defun kn-weld-assembly (owner)
  (let* ((path (kn-child owner "SN")) (obj (sd-pathname-to-obj path)) (n (length owner)))
    (cond
      ;; Lose Teile ohne Baugruppe, oder die Teile liegen selbst schon in SN.
      ((or (equal owner "/") (and (> n 3) (equal (subseq owner (- n 3)) "/SN"))) owner)
      ((and obj (sd-inq-assembly-p obj) (kn-writable-p path)) path)
      (obj (kn-note (format nil "~A ist keine beschreibbare Baugruppe. Naht abgelegt in: ~A" path owner)) owner)
      ((and (kn-do (create_assembly :name "SN" :owner owner)) (sd-pathname-to-obj path)) path)
      (t (kn-note (format nil "Baugruppe ~A konnte nicht angelegt werden. Naht abgelegt in: ~A" path owner)) owner))))

;; SN wird eine untrennbare Baugruppe (inseparable): Creo speichert sie dann mit
;; allen Naehten als eine Einheit. Nur bei neu angelegtem SN.
(defun kn-mark-assembly (path)
  (unless (kn-do (set_inseparable :master path))
    (kn-note (format nil "Baugruppe ~A konnte nicht als untrennbar (inseparable) gekennzeichnet werden." path))))

(defun kn-color-parts (paths color)
  (let ((rgb (sd-color-to-rgb color)))
    (unless (every (lambda (p) (kn-do (set_part_inst_color :parts p :color :rgb rgb))) paths)
      (kn-note "Die Farbe konnte nicht zugewiesen werden."))))

(defun kn-writable-p (owner)
  (or (equal owner "/")
      (let ((obj (sd-pathname-to-obj owner)))
        (not (or (sd-inq-obj-contents-read-only-p obj) (sd-inq-obj-instance-read-only-p obj))))))

;; ----------------------------------------------------------------------
;; Ablauf
;; ----------------------------------------------------------------------
(defun kn-why-text (nr)
  (format nil "Flaeche ~D: ~A" nr
    (case *kn-why*
      ((:angle :flat)
       (format nil "kein Winkel fuer eine Kehlnaht (moeglich sind ~D bis ~D Grad)." (round *kn-min-angle*) (round *kn-max-angle*)))
      (:beside
       (format nil "liegt parallel zur Grundflaeche, aber nicht direkt daneben (Spalt hoechstens ~,2F mm, Hoehenversatz hoechstens ~,2F mm)."
               (- *kn-max-gap* 0.01d0) (- *kn-max-step* 0.01d0)))
      (:small "Der Spalt ist zu gross fuer diese Nahtdicke. Bitte a erhoehen.")
      (t (format nil "beruehrt die Grundflaeche nicht (Spalt hoechstens ~,2F mm, einstellbar unter Max. Spalt)." (- *kn-max-gap* 0.01d0))))))

;; ----------------------------------------------------------------------
;; Nahtzug schliessen: Bei mehreren gewaehlten Flaechen fehlende Flaechen
;; ergaenzen und Stuecke entfernen, die ueber eine Ecke hinaus weiterlaufen.
;; ----------------------------------------------------------------------
;; Lage von P auf einer Reihe von Querschnitten: (Abstand Laengenanteil Laenge
;; Querschnitt)
(defun kn-place (row p)
  (let ((sum 0.0d0) (best nil) (at 0.0d0) (sec (first row)))
    (loop while (cdr row) do
      (let* ((a (kn-root (first row))) (d (kn-sub (kn-root (second row)) a)) (dd (kn-dot d d))
             (f (if (> dd 0.0d0) (max 0.0d0 (min 1.0d0 (/ (kn-dot (kn-sub p a) d) dd))) 0.0d0))
             (x (kn-dist p (kn-go a d f))))
        (when (or (null best) (< x best)) (setq best x at (+ sum (* f (sqrt dd))) sec (first row)))
        (incf sum (sqrt dd))
        (setq row (cdr row))))
    (list (or best 1.0d9) (if (> sum 0.0d0) (/ at sum) 0.0d0) sum sec)))

;; Enden der Kehlnahtstuecke als (Querschnitt Flaeche)
(defun kn-tips (segs)
  (let ((out nil))
    (dolist (s segs (reverse out))
      (push (list (kn-start s) (kn-seg-face s)) out)
      (push (list (kn-end s) (kn-seg-face s)) out))))

;; Trifft ein Nahtende mitten auf ein anderes Stueck, dieses dort teilen.
(defun kn-split-tees (segs tips reach)
  (let ((out nil))
    (dolist (a segs)
      (let* ((row (funcall (nth 4 a) 60)) (len (kn-seg-length a)) (marks nil) (from 0.0d0))
        (when (and (cdr row) (> len (* 2.0d0 reach)))
          (dolist (tip tips)
            (unless (eq (second tip) (kn-seg-face a))
              (let ((x (kn-place row (kn-root (first tip)))))
                (when (and (<= (first x) reach) (< reach (* len (second x)) (- len reach))
                           (> (kn-dot (kn-n0 (first tip)) (kn-n0 (fourth x))) 0.8d0)
                           (< (abs (kn-dot (kn-t (first tip)) (kn-t (fourth x)))) 0.9d0))
                  (push (second x) marks))))))
        (dolist (m (sort marks #'<))
          (when (> (* len (- m from)) 0.5d0)
            (let ((part (kn-seg-part a from m)))
              (push part out)
              (push (kn-root (kn-end part)) *kn-tees*)
              (setq from m))))
        (push (if (= from 0.0d0) a (kn-seg-part a from 1.0d0)) out)))
    (reverse out)))

;; Stossen A und B an einer Stelle zusammen, an der eine Naht geteilt wurde?
(defun kn-tee-p (a b)
  (and *kn-tees* (eq (kn-seg-face a) (kn-seg-face b)) (< (kn-dist (kn-root (kn-end a)) (kn-root (kn-start b))) 0.05d0)
       (some (lambda (p) (< (kn-dist p (kn-root (kn-start b))) 0.05d0)) *kn-tees*)))

;; Verbindung zweier Kehlnahtstuecke. Mit *KN-FAR* werden gerade Stuecke auch
;; ueber eine etwas groessere Luecke hinweg bis zur gemeinsamen Ecke verlaengert.
(defun kn-link (a b f0)
  (unless (kn-tee-p a b)
    (or (kn-joint a b f0)
        (when (and *kn-far* (eq (kn-kind a) :line) (eq (kn-kind b) :line))
          (let ((jt (kn-joint a b f0 *kn-far*)))
            (and jt (member (first jt) '(:convex :concave)) jt))))))
(defun kn-link-beside (a b f0)
  (unless (kn-tee-p a b) (kn-beside-joint a b f0)))

;; Lage von Punkt P zur Flaeche am Nahtende TIP: positiv = vor der Flaeche
(defun kn-before (tip p) (kn-dot (kn-sub p (kn-root (first tip))) (kn-n1 (first tip))))

;; Fuehrt der Nahtzug am Ende TIP auf das Stueck SEG weiter (Innenecke)?
(defun kn-leads-on-p (tip seg reach)
  (and (not (kn-same-face-p (second tip) (kn-seg-face seg)))
       (<= (min (kn-dist (kn-root (first tip)) (kn-root (kn-start seg)))
                (kn-dist (kn-root (first tip)) (kn-root (kn-end seg)))) reach)
       (> (max (kn-before tip (kn-root (kn-start seg))) (kn-before tip (kn-root (kn-end seg)))) (+ 0.5d0 reach))))
(defun kn-same-face-p (a b) (or (eq a b) (kn-same-surface-p a b)))

;; Laeuft ein Nahtzug nur ueber eine Ecke hinaus weiter? Dann liegt er ganz hinter
;; einem Nahtende, an dem der Zug auf derselben gewaehlten Flaeche nach vorne
;; weitergeht. Eine ganze gewaehlte Flaeche faellt deshalb nie weg.
(defun kn-stub-p (chain all tips reach)
  (let* ((items (first chain)) (face (kn-seg-face (first items))))
    (and (not (third chain))
         (every (lambda (s) (eq face (kn-seg-face s))) items)
         (every (lambda (j) (or (null j) (member (first j) '(:smooth :bridge)))) (second chain))
         (not (some (lambda (tip) (some (lambda (s) (kn-leads-on-p tip s reach)) items)) tips))
         (some (lambda (tip)
                 (and (not (kn-same-face-p face (second tip)))
                      (every (lambda (s) (< (max (kn-before tip (kn-root (kn-start s))) (kn-before tip (kn-root (kn-end s)))) 0.5d0))
                             items)
                      (some (lambda (s) (and (eq face (kn-seg-face s)) (kn-leads-on-p tip s reach))) all)))
               tips))))

;; Flaechen der beteiligten Bauteile: (SEL_ITEM Flaeche Nahtstuecke), die
;; Nahtstuecke werden erst bei Bedarf gesucht.
(defun kn-candidates (paths)
  (let ((out nil))
    (dolist (path paths out)
      (dolist (sel (kn-select path *sd-face-seltype*)) (push (list sel (kn-face-data sel) :open) out)))))

;; Liegt die Flaeche am Nahtende S? OUT zeigt vom Nahtstueck weg.
(defun kn-near-p (face s out reach)
  (let ((p (kn-go (kn-root s) (kn-r1 s) (+ 0.5d0 (kn-gap s)))) (n (kn-n1 s)))
    ;; Zuerst billig aussortieren, das Bauteil kann viele Flaechen haben.
    (and (cond ((kn-plane-p face)
                (and (< (abs (kn-dot (fifth face) (kn-n0 s))) 0.95d0)
                     (< (abs (kn-dot (kn-sub p (fourth face)) (fifth face))) (+ 2.0d0 reach))))
               ((kn-cylinder-p face)
                (< (abs (- (kn-len (kn-across (kn-sub p (fourth face)) (fifth face))) (sixth face))) (+ 2.0d0 reach)))
               (t t))
         (some (lambda (k)
                 (kn-on-face-p (list nil nil nil nil nil nil (list (first face)))
                               (kn-go (kn-go p out (first k)) n (second k)) reach))
               '((0.0d0 0.0d0) (0.0d0 -0.5d0) (0.0d0 0.5d0) (0.5d0 0.0d0) (0.5d0 -0.5d0) (0.5d0 0.5d0)
                 (0.0d0 -1.5d0) (0.0d0 1.5d0) (1.5d0 0.0d0) (1.5d0 -1.5d0))))))

;; Vom freien Ende von SEG (mit BACK: vom Anfang) an fehlenden Flaechen entlang bis
;; zu einem der Stuecke TARGETS oder mitten auf ein Stueck aus TEES. Liefert
;; (Laenge Stuecke Ziel) oder NIL, wenn der Weg nirgends hinfuehrt.
(defun kn-walk (seg back targets tees known cands f0 edges0 reach limit)
  (let ((cur seg) (path nil) (len 0.0d0) (found nil) (go-on t) (steps 0))
    (labels ((kn-jt (s) (if back (kn-link s cur f0) (kn-link cur s f0)))
             (kn-rest (s)
               ;; CUR endet mitten auf S: der Teil von S, auf dem es weitergeht
               (let* ((n (kn-seg-length s)) (tip (if back (kn-start cur) (kn-end cur)))
                      (x (kn-place (funcall (nth 4 s) 60) (kn-root tip))))
                 (when (and (<= (first x) reach) (< reach (* n (second x)) (- n reach)))
                   (let* ((part (if back (kn-seg-part s 0.0d0 (second x)) (kn-seg-part s (second x) 1.0d0))) (jt (kn-jt part)))
                     (and jt (eq (first jt) :concave) part)))))
             (kn-segs-of (cand)
               (when (eq (third cand) :open)
                 (let ((f1 (kn-face (first cand) nil)))
                   (setf (nth 2 cand) (if (kn-beside-p f0 f1) nil (kn-find-segments f0 f1 edges0)))))
               (third cand)))
      (loop while (and go-on (< steps 40)) do
        (let ((hit (and path (some (lambda (s) (and (kn-jt s) s)) targets))))
          (incf steps)
          (cond
            (hit (setq found (list len path hit) go-on nil))
            ((and path (some #'kn-rest tees)) (setq found (list len path nil) go-on nil))
            (t
             (let ((next nil) (best nil) (s (if back (kn-start cur) (kn-end cur))))
               (dolist (cand cands)
                 (when (kn-near-p (second cand) s (kn-mul (kn-t s) (if back -1.0d0 1.0d0)) reach)
                   (dolist (x (kn-segs-of cand))
                     (unless (kn-covered-p x (append path known))
                       (let* ((jt (kn-jt x)) (part (if jt x (kn-rest x))) (dist (cond (jt (nth 4 jt)) (part (nth 4 (kn-jt part))))))
                         (when (and part (or (null best) (< dist best))) (setq next part best dist)))))))
               (if next (setq path (cons next path) len (+ len (kn-seg-length next)) cur next) (setq go-on nil))
               (when (> len limit) (setq go-on nil)))))))
      found)))

;; Liefert (Kehlnahtstuecke V-Nahtstuecke). Ergaenzt wird nur, was eine Luecke ganz
;; schliesst: eine einzelne Flaeche, wenn sie nicht laenger ist als die gewaehlten
;; Naehte, mehrere hintereinander nur bis zur halben Laenge.
(defun kn-complete (segs flush f0 edges0)
  (let* ((reach (max 2.0d0 *kn-max-gap*)) (*kn-why* nil) (*kn-wide* nil) (budget 0.0d0) (tips nil) (chains nil)
         (cands nil) (ways nil) (used nil) (added nil) (dropped 0.0d0) (firsts nil) (lasts nil) (all nil) (loose nil))
    (setq segs (kn-split-tees segs (kn-tips segs) reach) tips (kn-tips segs))
    (dolist (s segs) (incf budget (kn-seg-length s)))
    ;; Ueberstaende zaehlen beim Suchen nicht mit.
    (dolist (c (kn-chains segs f0 #'kn-link))
      (if (kn-stub-p c segs tips reach) (setq loose (append loose (first c))) (unless (third c) (push c chains))))
    (setq chains (reverse chains))
    (when chains
      (setq cands (kn-candidates (remove-duplicates (mapcar (lambda (s) (second (kn-seg-face s))) segs) :test #'equal))
            firsts (mapcar (lambda (c) (first (first c))) chains) lasts (mapcar (lambda (c) (first (last (first c)))) chains))
      (dolist (c chains)
        ;; Ein Zug aus nur einer Flaeche wird nicht mit sich selbst geschlossen.
        (let* ((a (first (first c))) (b (first (last (first c)))) (many (cdr (remove-duplicates (mapcar #'kn-seg-face (first c)))))
               (tees (remove-if (lambda (s) (or (member s loose) (and (not many) (or (eq s a) (eq s b))))) segs))
               (way (kn-walk b nil (remove-if (lambda (s) (and (not many) (eq s a))) firsts) tees segs cands f0 edges0 reach budget)))
          (when way (push (list (first way) (second way) (list b :end) (list (third way) :start)) ways))
          (setq way (kn-walk a t (remove-if (lambda (s) (and (not many) (eq s b))) lasts) tees segs cands f0 edges0 reach budget))
          (when way (push (list (first way) (second way) (list a :start) (list (third way) :end)) ways))))
      (dolist (w (sort ways (lambda (x y) (< (first x) (first y)))))
        (unless (or (> (* (first w) (if (cdr (second w)) 2.0d0 1.0d0)) budget) (some (lambda (u) (or (equal u (third w)) (and (first (fourth w)) (equal u (fourth w))))) used)
                    (some (lambda (s) (kn-covered-p s (append added segs))) (second w)))
          (setq budget (- budget (first w)) added (append added (second w)) used (append used (list (third w) (fourth w)))))))
    (when added
      (kn-note (format nil "Zum Schliessen des Nahtzugs ergaenzte Flaechen: ~D" (length (remove-duplicates (mapcar #'kn-seg-face added)))))
      (setq segs (append segs added)))
    ;; Mit den ergaenzten Stuecken noch einmal teilen, dann Ueberstaende weglassen.
    (setq segs (kn-split-tees segs (kn-tips segs) reach) tips (kn-tips segs) flush (kn-split-tees flush tips reach)
          all (append segs flush))
    (labels ((kn-clean (items link)
               (dolist (c (kn-chains items f0 link))
                 (when (kn-stub-p c all tips reach)
                   (dolist (s (first c)) (incf dropped (kn-seg-length s)))
                   (setq items (remove-if (lambda (s) (member s (first c))) items))))
               items))
      (setq segs (kn-clean segs #'kn-link) flush (kn-clean flush #'kn-link-beside)))
    (when (> dropped 0.0d0) (kn-note (format nil "Ueberstehende Naht entfernt (~,1F mm)." dropped)))
    (list segs flush)))

;; Alles berechnen, bevor das Modell geaendert wird. Liefert die Plaene.
;; Alles, was zwischen zwei Flaechen moeglich ist: (Kehl-oder-V-Naehte
;; Radius-und-Ecknaehte). Mit BESIDE zaehlen notfalls auch Nachbarflaechen.
(defun kn-seek (f0 f1 edges0 beside)
  (let* ((found (kn-find-segments f0 f1 edges0))
         (more (append (unless (kn-beside-p f0 f1) (kn-find-ridges f0 f1))
                       (when (kn-touch f0 f1) (kn-find-flares f0 f1 (kn-all-edges f0 :on0 edges0) (kn-all-edges f1 :on1 nil))))))
    (unless (or found more (null beside)) (setq more (kn-flares-beside f0 f1 edges0)))
    ;; Wo eine Ecknaht rund um eine Gehrung laeuft, ersetzt sie die Kehlnaht.
    (when more (setq found (remove-if (lambda (s) (kn-covered-p s more (+ 0.2d0 *kn-max-gap*))) found)))
    (list found more)))

;; Koerper aus Kehlnaht-, V-Naht- und Radius-/Ecknahtstuecken einer Grundflaeche.
;; Nahtzuege kuerzer als LEAST entfallen.
(defun kn-make-plans (segs flush grooves f0 a least)
  (let ((plans nil))
    (labels ((kn-each (items link make)
               (dolist (whole (kn-chains items f0 link))
                 (when (>= (kn-sum (first whole)) least)
                   (dolist (chain (kn-divide whole))
                     (let ((plan (funcall make chain f0 a)))
                       (when (first plan) (push plan plans))))))))
      (kn-each segs #'kn-link #'kn-plan-chain)
      (kn-each flush #'kn-link-beside #'kn-plan-flush)
      (kn-each grooves #'kn-link-groove #'kn-plan-groove))
    (reverse plans)))

(defun kn-plan (a base others)
  (let* ((f0 (kn-face base t)) (edges0 (kn-face-edges f0 :on0)) (segs nil) (flush nil) (grooves nil) (paths (list (second f0))) (nr 0)
         (plans nil) (done nil) (*kn-tees* nil) (*kn-far* nil)
         (*kn-parts* (remove-duplicates (mapcar #'sd-inq-obj-pathname others) :test #'equal)))
    (dolist (sel others)
      (incf nr) (setq *kn-why* nil *kn-wide* nil)
      (let ((f1 (kn-face sel nil)))
        ;; Zweite Haelfte eines schon erfassten Rohres ueberspringen.
        (unless (and (kn-cylinder-p f1) (some (lambda (f) (kn-same-surface-p f f1)) done))
          (push f1 done)
          (let* ((data (kn-seek f0 f1 edges0 t)) (found (first data)) (more (second data)))
            (setq grooves (append grooves more))
            (cond
              ((or found more)
               (if (kn-beside-p f0 f1) (setq flush (append flush found)) (setq segs (append segs found)))
               (setq paths (append paths (list (second f1))))
               (when more (setq *kn-wide* nil *kn-why* nil))
               (when *kn-wide*
                 (kn-note (format nil "Flaeche ~D: Stellenweise ist der Spalt groesser als ~,2F mm. Dort ist keine Naht." nr (- *kn-max-gap* 0.01d0))))
               (when (eq *kn-why* :flat)
                 (kn-note (format nil "Flaeche ~D: Stellenweise ist der Winkel zu flach fuer eine Kehlnaht. Dort ist keine Naht." nr))))
              ((and (kn-cylinder-p f1) (< (sixth f1) 1.0d0)) nil)
              (t (when (kn-beside-p f0 f1) (setq *kn-why* :beside))
                 (kn-note (kn-why-text nr))))))))
    ;; Einzelne Flaechen bleiben, wie sie gewaehlt wurden.
    (when (and *kn-close* segs (cdr others))
      (let ((data (kn-complete segs flush f0 edges0))) (setq segs (first data) flush (second data)))
      (setq *kn-far* (max 2.0d0 *kn-max-gap* (* 1.5d0 a))))
    (setq plans (kn-make-plans segs flush grooves f0 a 0.0d0))
    (kn-space-note)
    (list (kn-add-scales plans) paths)))

;; ----------------------------------------------------------------------
;; Ganze Baugruppe: alle Stellen suchen, an denen sich Bauteile beruehren.
;; Je Stelle wird die Flaeche zur Grundflaeche, an der die meiste Naht liegt.
;; ----------------------------------------------------------------------
;; Teile mit diesen Woertern im Namen werden geschraubt und nicht geschweisst.
(defparameter *kn-no-weld* '("schraube" "mutter" "unterleg" "federring" "sicherungsring" "screw" "washer"))
;; So weit muss es vor der Naht frei sein, sonst kommt man mit dem Brenner nicht hin.
(defparameter *kn-free-way* 300.0d0)
;; In Bohrungen bis zu diesem Radius wird nicht geschweisst (Schraubenloecher).
(defparameter *kn-small-hole* 15.0d0)

;; Quader (Min Max) um Punkte, um M vergroessert
(defun kn-box (points m)
  (labels ((kn-low (get) (- (apply #'min (mapcar get points)) m))
           (kn-high (get) (+ (apply #'max (mapcar get points)) m)))
    (let ((x (lambda (p) (gpnt3d_x p))) (y (lambda (p) (gpnt3d_y p))) (z (lambda (p) (gpnt3d_z p))))
      (list (kn-vec (kn-low x) (kn-low y) (kn-low z)) (kn-vec (kn-high x) (kn-high y) (kn-high z))))))

(defun kn-boxes-meet-p (a b)
  (every (lambda (get) (and (<= (funcall get (first a)) (funcall get (second b))) (<= (funcall get (first b)) (funcall get (second a)))))
         (list (lambda (p) (gpnt3d_x p)) (lambda (p) (gpnt3d_y p)) (lambda (p) (gpnt3d_z p)))))

;; Quader um eine Kurve; zwischen den Punkten kann ein Bogen etwas weiter hinausreichen.
(defun kn-curve-box (curve)
  (let ((points nil))
    (dotimes (i 9) (let ((p (first (funcall (first curve) (/ i 8.0d0))))) (when p (push p points))))
    (kn-box points (+ 0.1d0 *kn-max-gap* (if (> (kn-dist (first points) (first (last points))) (* 0.999d0 (second curve))) 0.0d0 (* 0.02d0 (second curve)))))))

;; Gemeinsamer Bereich zweier Quader
(defun kn-overlap (a b)
  (labels ((kn-two (fn p q) (kn-vec (funcall fn (gpnt3d_x p) (gpnt3d_x q)) (funcall fn (gpnt3d_y p) (gpnt3d_y q)) (funcall fn (gpnt3d_z p) (gpnt3d_z q)))))
    (list (kn-two #'max (first a) (first b)) (kn-two #'min (second a) (second b)))))

(defun kn-part-box (path)
  (let ((ends (sd-inq-exact-box (sd-pathname-to-obj path) (kn-vec 0.0d0 0.0d0 1.0d0) (kn-vec 1.0d0 0.0d0 0.0d0)
                                :source-space :global :dest-space :global)))
    (and ends (kn-box ends *kn-max-gap*))))

;; Bauteile unter OBJ: (Teile vorhandene-Naehte uebersprungene-Teile), je Teil (Pfad Quader)
(defun kn-collect (obj)
  (let ((parts nil) (welds nil) (left nil))
    (labels ((kn-visit (o)
               (dolist (c (sd-inq-obj-children o))
                 (let* ((path (sd-inq-obj-pathname c)) (name (string-downcase (first (last (sd-pathname-to-pathlist path))))))
                   (cond
                     ((sd-inq-assembly-p c) (kn-visit c))
                     ((not (kn-solid-p path)) nil)
                     ((some (lambda (w) (search w name)) *kn-no-weld*) (push path left))
                     (t (let ((box (kn-part-box path)))
                          (when box (if (search "schweissnaht_" name) (push (list path box) welds) (push (list path box) parts))))))))))
      (kn-visit obj))
    (list (reverse parts) welds left)))

;; Flaechen eines Bauteils: (Flaeche Quader Bauteilquader), der Quader der Flaeche
;; entsteht bei Bedarf.
;; Teilflaechen derselben Flaeche zaehlen zusammen.
(defun kn-part-faces (part)
  (let ((rows nil) (path (first part)))
    (dolist (sel (kn-select path *sd-face-seltype*))
      (let* ((face (kn-face-data sel)) (same (find-if (lambda (r) (kn-same-surface-p face (first (first r)))) rows)))
        (if same (push sel (second (first same))) (push (list (list face (list sel))) rows))))
    (mapcar (lambda (r)
              (let ((face (append (first (first r)) (list (reverse (second (first r)))))))
                (push (list face nil nil) *kn-cache*)
                (list face nil (second part))))
            (reverse rows))))

(defun kn-row-box (row)
  (or (second row)
      (let* ((*kn-zone* nil) (edges (kn-face-edges (first row) :on1)) (boxes (mapcar #'second (nth 2 (assoc (first row) *kn-cache* :test #'eq)))))
        (setf (second row) (if edges (kn-box (append (mapcar #'first boxes) (mapcar #'second boxes)) 0.0d0) (third row))))))

;; Kann die Flaeche den Quader BOX beruehren?
(defun kn-row-near-p (row box)
  (let ((face (first row)))
    (and (or (not (kn-plane-p face))
             (let* ((m (kn-mix (first box) (second box) 0.5d0)) (h (kn-sub (second box) m)) (n (fifth face)))
               (<= (abs (kn-dot (kn-sub m (fourth face)) n))
                   (+ (* (abs (gpnt3d_x n)) (gpnt3d_x h)) (* (abs (gpnt3d_y n)) (gpnt3d_y h)) (* (abs (gpnt3d_z n)) (gpnt3d_z h))))))
         (kn-boxes-meet-p (kn-row-box row) box))))

;; Querschnitt der fertigen Naht an einer Stelle: (Dreieck Richtung-nach-aussen)
(defun kn-outside (s)
  (let* ((a *kn-a*)
         (tri (cond ((eq (nth 8 s) :ridge) (let ((p (kn-ridge-points s a))) (list (first p) (second p) (fourth p))))
                    ((consp (nth 8 s)) (kn-flare-triangle s a))
                    ((nth 8 s) (kn-beside-triangle s a))
                    (t (kn-triangle s a nil))))
         (across (and tri (kn-unit (kn-across (kn-sub (third tri) (second tri)) (kn-t s))))) (up (and across (kn-unit (kn-cross across (kn-t s))))))
    (when up
      (list tri (if (< (kn-dot up (kn-sub (second tri) (first tri))) 0.0d0) (kn-mul up -1.0d0) up)))))

;; Liegt die Naht in einer kleinen Bohrung von FACE?
(defun kn-in-hole-p (face s n)
  (and (kn-cylinder-p face) (<= (sixth face) *kn-small-hole*)
       (< (kn-dot n (kn-across (kn-sub (kn-root s) (fourth face)) (fifth face))) 0.0d0)))

;; Kommt man an die Stelle S heran? Geprueft wird in mehreren Richtungen.
(defun kn-reachable-p (s parts)
  (let ((data (kn-outside s)))
    (when data
      (let* ((up (second data)) (tt (kn-t s)) (p (kn-go (kn-mix (second (first data)) (third (first data)) 0.5d0) up 0.5d0)))
        (some (lambda (w)
                (some (lambda (z)
                        (let ((d (kn-unit (kn-add (kn-mul (kn-rotate-vec up tt (kn-rad w)) (cos (kn-rad z))) (kn-mul tt (sin (kn-rad z)))))))
                          (let ((way (kn-box (list p (kn-go p d *kn-free-way*)) 0.0d0)))
                            (not (some (lambda (part)
                                         (and (kn-boxes-meet-p (second part) way)
                                              (let ((hits (sd-get-faces-along-ray (sd-pathname-to-obj (first part)) p d :include-details t :in-dir-only t)))
                                                (and hits (< (third (first hits)) *kn-free-way*)))))
                                       parts)))))
                      '(0.0d0 30.0d0 -30.0d0 50.0d0 -50.0d0)))
              '(0.0d0 20.0d0 -20.0d0))))))

;; Punkt mitten im Nahtprofil, K = Anteil von der Spitze bis zur Sichtflaeche
(defun kn-core (s &optional (k 0.6d0))
  (let ((tri (first (kn-outside s))))
    (if tri (kn-mix (first tri) (kn-mix (second tri) (third tri) 0.5d0) k) (kn-root s))))

;; Ist das Nahtstueck schon geplant? Verglichen wird die Mitte des Profils, weil
;; verschiedene Naehte dieselbe Wurzel haben koennen.
(defun kn-planned-p (seg others)
  (let* ((s (second (funcall (nth 4 seg) 2))) (p (and s (kn-core s))))
    (or (null p)
        (some (lambda (o)
                (let ((row (assoc o (first *kn-memo*) :test #'eq)))
                  (unless row
                    (setq row (list o (mapcar #'kn-core (if (eq (kn-kind o) :line) (kn-sections o) (funcall (nth 4 o) 60)))))
                    (setf (first *kn-memo*) (cons row (first *kn-memo*))))
                  (some (lambda (a b)
                          (let* ((d (kn-sub b a)) (dd (kn-dot d d)) (f (if (> dd 0.0d0) (max 0.0d0 (min 1.0d0 (/ (kn-dot (kn-sub p a) d) dd))) 0.0d0)))
                            (< (kn-dist p (kn-go a d f)) (* 0.35d0 *kn-a*))))
                        (second row) (cdr (second row)))))
              others))))

;; Liegt an der Stelle S schon eine Naht aus WELDS?
(defun kn-welded-p (s welds)
  (when welds
    ;; Mehrere Tiefen, die vorhandene Naht kann duenner sein.
    (some (lambda (k)
            (let ((p (kn-core s k)))
              (some (lambda (w) (and (kn-boxes-meet-p (second w) (list p p)) (kn-inside-p (first w) p))) welds)))
          '(0.6d0 0.25d0 0.9d0))))

;; V-Naht gegenueber einer schon geplanten: Im duennen Blech wuerden sich beide
;; ueberschneiden.
(defun kn-through-p (seg others)
  (let ((s (second (funcall (nth 4 seg) 2))))
    (and s (some (lambda (o)
                   (some (lambda (q)
                           (and (< (kn-dot (kn-n0 s) (kn-n0 q)) -0.9d0)
                                (let ((d (kn-sub (kn-root q) (kn-root s))))
                                  (and (< (kn-len (kn-across (kn-across d (kn-n0 s)) (kn-t s))) (* 2.0d0 *kn-a*))
                                       (< (abs (kn-dot d (kn-n0 s))) (* 2.0d0 *kn-a*))))))
                         (funcall (nth 4 o) 60)))
                 others))))

(defun kn-sum (segs) (let ((sum 0.0d0)) (dolist (s segs sum) (incf sum (nth 5 s)))))

;; Nahtstuecke zwischen zwei Flaechen, die man auch schweissen kann:
;; (Kehlnaehte V-Naehte Radius-und-Ecknaehte unerreichbar Laenge-ohne-V-Naht). Die Laenge
;; zaehlt auch vorhandene Naehte mit. ZONE = Bereich, in dem
;; sich die Flaechen beruehren koennen.
(defun kn-usable (f0 f1 zone parts welds)
  (let* ((*kn-zone* zone) (welds (remove-if-not (lambda (w) (kn-boxes-meet-p (second w) zone)) welds))
         (*kn-parts* (mapcar #'first (remove-if-not (lambda (p) (kn-boxes-meet-p (second p) zone)) parts)))
         (data (kn-seek f0 f1 (kn-face-edges f0 :on0) nil)) (hidden nil))
    (labels ((kn-keep (segs)
               (remove-if-not
                 (lambda (seg)
                   (let ((secs (butlast (cdr (funcall (nth 4 seg) 6)))))
                     (cond ((null secs) nil)
                           ;; Eng geprueft, sonst uebersieht man eine unterbrochene Naht.
                           ((and welds (some (lambda (s) (kn-welded-p s welds))
                                             (butlast (cdr (funcall (nth 4 seg) (max 6 (min 400 (ceiling (nth 5 seg) 8.0d0)))))))) nil)
                           ((or (kn-in-hole-p f0 (first secs) (kn-n0 (first secs))) (kn-in-hole-p f1 (first secs) (kn-n1 (first secs)))) (setq hidden t) nil)
                           ((some (lambda (s) (kn-reachable-p s parts)) (list (first secs) (third secs) (first (last secs)))) t)
                           (t (setq hidden t) nil))))
                 segs)))
      (let* ((found (kn-keep (first data))) (more (kn-keep (second data))) (flush (kn-beside-p f0 f1))
             (main (+ (if flush 0.0d0 (kn-sum (first data))) (kn-sum (second data)))))
        (if flush (list nil found more hidden main) (list found nil more hidden main))))))

;; Paare (Flaeche0 Flaeche1 Bereich Ergebnis) mit Naht zwischen zwei Bauteilen
(defun kn-part-pairs (p0 p1 rows0 rows1 parts welds)
  (let ((out nil) (box0 (second p0)) (box1 (second p1)) (main 0.0d0) (flush 0.0d0))
    (let ((near0 (remove-if-not (lambda (r) (kn-row-near-p r box1)) rows0)) (near1 (remove-if-not (lambda (r) (kn-row-near-p r box0)) rows1)))
      (dolist (r0 near0)
        (dolist (r1 near1)
          (let ((f0 (first r0)) (f1 (first r1)))
            (when (and (kn-boxes-meet-p (second r0) (second r1)) (not (and (eq (third f0) :other) (eq (third f1) :other)))
                       ;; Flach aufeinander liegende Flaechen selbst haben keine Naht.
                       (not (and (kn-plane-p f0) (kn-plane-p f1) (< (kn-dot (fifth f0) (fifth f1)) -0.996d0))))
              (let* ((zone (kn-overlap (second r0) (second r1))) (data (kn-usable f0 f1 zone parts welds)))
                (when (fourth data) (kn-note "Naehte innen in Rohren oder engen Hohlraeumen sind ausgelassen."))
                (incf main (fifth data))
                (incf flush (kn-sum (second data)))
                (when (or (first data) (second data) (third data)) (push (list f0 f1 zone data) out))))))))
    ;; Buendige Stirnseiten neben einer Kehlnaht bekommen keine V-Naht.
    (if (< flush (* 0.25d0 main))
        (remove-if-not (lambda (x) (or (first (fourth x)) (third (fourth x)))) out)
      out)))

;; Koerper zweier Nahtplaene, die mit einem ganzen Profil aneinander stossen, werden
;; ein Teil, zum Beispiel rund um eine Gehrung.
(defun kn-plan-points (plan)
  (let ((out nil))
    (dolist (g (first plan) out)
      (dolist (piece (first g))
        (dolist (p (second piece)) (push p out))
        (if (eq (first piece) :turn)
            (dolist (p (second piece)) (push (kn-rotate-pnt p (third piece) (fourth piece) (fifth piece)) out))
          (dolist (p (third piece)) (push p out)))))))

(defun kn-join-plans (plans)
  (let ((out nil))
    (dolist (plan plans)
      (let ((points (kn-plan-points plan)) (again t)
            ;; Mit Raupen stehen V-Naehte etwas hoeher als Ecknaehte.
            (tol (if *kn-bead* (* 0.25d0 *kn-a*) 0.02d0)))
        ;; Nur Naehte ohne Schnitt mit einem Bauteil, sonst wuerde dieser die andere treffen.
        (unless (or (second plan) (third plan))
          (loop while again do
            (let ((mate (find-if (lambda (o)
                                   (and (not (second (first o))) (not (third (first o)))
                                        (let ((same nil))
                                          (dolist (p points)
                                            (when (and (null (nthcdr 2 same)) (some (lambda (q) (< (kn-dist p q) tol)) (second o))
                                                       (not (some (lambda (q) (< (kn-dist p q) (+ 0.1d0 (* 2.0d0 tol)))) same)))
                                              (push p same)))
                                          (nthcdr 2 same))))
                                 out)))
              (setq again nil)
              (when mate
                (let* ((m (first mate)) (ga (fourth m)) (gb (fourth plan)))
                  (setq plan (list (append (first m) (first plan)) nil nil
                                   (if (and ga gb)
                                       (list (remove-duplicates (append (first ga) (first gb)) :test #'equal) (list (append (first (second ga)) (first (second gb)))))
                                     (or ga gb)))
                        points (append points (second mate)) out (remove-if (lambda (o) (eq o mate)) out) again t))))))
        (push (list plan points) out)))
    (mapcar #'first (reverse out))))

;; Eine ganze Baugruppe hat mehr Naht, deshalb sind auch mehr Schuppen erlaubt.
(defun kn-plan-assembly (a top)
  (let* ((*kn-bead-max* (* 3 *kn-bead-max*)) (data (kn-collect (sd-pathname-to-obj top))) (parts (first data)) (welds (second data)) (*kn-cache* nil) (*kn-memo* (list nil)) (rows nil) (pairs nil)
         (plans nil) (done nil) (flat nil) (*kn-tees* nil) (*kn-far* nil) (*kn-parts* nil))
    (labels ((kn-rows (p) (let ((r (assoc p rows :test #'eq))) (unless r (setq r (list p (kn-part-faces p))) (push r rows)) (second r)))
             ;; Flaechen eines Paares, die Grundflaeche sein koennen
             (kn-ends (x) (if (fifth x) (list (first x)) (list (first x) (second x))))
             (kn-total (data) (+ (kn-sum (first data)) (kn-sum (second data)) (kn-sum (third data))))
             (kn-worth (face)
               (let ((sum 0.0d0))
                 (dolist (x pairs sum)
                   (when (member face (kn-ends x) :test #'eq) (incf sum (kn-total (fourth x))))))))
      (do ((list parts (cdr list))) ((null list))
        (dolist (q (cdr list))
          (when (kn-boxes-meet-p (second (first list)) (second q))
            (setq pairs (append pairs (kn-part-pairs (first list) q (kn-rows (first list)) (kn-rows q) parts welds))))))
      (loop while pairs do
        (let ((base nil) (best -1.0d0) (seen nil) (later nil) (segs nil) (flush nil) (grooves nil))
          (dolist (x pairs)
            (dolist (f (kn-ends x))
              (unless (member f seen :test #'eq)
                (push f seen)
                (let ((w (kn-worth f))) (when (> w (+ best 0.001d0)) (setq best w base f))))))
          (dolist (x pairs)
            (when (member base (kn-ends x) :test #'eq)
              (let ((data (if (eq base (first x)) (fourth x) (kn-usable base (first x) (third x) parts welds))))
                ;; Geht umgekehrt deutlich weniger, bleibt das Paar fuer die andere Flaeche.
                (when (< (kn-total data) (* 0.7d0 (kn-total (fourth x))))
                  (push (append x (list t)) later) (setq data nil))
                (dolist (s (first data)) (unless (kn-planned-p s done) (push s segs)))
                (dolist (s (second data)) (unless (or (kn-planned-p s flat) (kn-through-p s flat)) (push s flush)))
                (dolist (s (third data)) (unless (kn-planned-p s done) (push s grooves))))))
          (setq pairs (append (remove-if (lambda (x) (member base (kn-ends x) :test #'eq)) pairs) (reverse later)))
          (setq done (append segs grooves done) flat (append flush flat))
          (setq plans (append plans (kn-make-plans (reverse segs) (reverse flush) (reverse grooves) base a (* 1.5d0 a)))))))
    (cond ((null (cdr parts)) (kn-note "In der Baugruppe liegen keine zwei Bauteile."))
          ((and (null plans) welds) (kn-note "Es wurde keine Stelle ohne Naht gefunden, an der sich Bauteile beruehren."))
          ((null plans) (kn-note (format nil "Es wurden keine Bauteile gefunden, die sich beruehren (Spalt hoechstens ~,2F mm, einstellbar unter Max. Spalt)."
                                         (- *kn-max-gap* 0.01d0)))))
    (when (third data) (kn-note (format nil "Nicht geschweisst, weil nach dem Namen Schrauben, Muttern oder Scheiben: ~D Teile." (length (third data)))))
    (kn-space-note)
    (list (kn-add-scales (kn-join-plans plans)) nil)))

(defun kn-message (head notes)
  (let ((text head))
    (dolist (n (reverse notes) text)
      (setq text (concatenate 'string text (format nil "~%- ") n)))))

(defun kn-restore (mode wp)
  (unless (eq mode (sd-inq-geometry-mode))
    (sd-call-cmds (geometry_mode mode) :success t :failure (display "Schweissnaht V3_010: Geometriemodus bitte pruefen.")))
  (when (and wp (sd-pathname-to-obj wp))
    (sd-call-cmds (current_wp wp) :success t :failure (display "Schweissnaht V3_010: Arbeitsebene bitte pruefen."))))

;; SHOW schaltet Protokoll und Hinweise. Entsteht gar keine Naht, wird das
;; immer gemeldet.
;; COLOR ist NIL oder eine Creo-Farbnummer. Mit BROKEN wird die Naht unterbrochen:
;; Stuecke der Laenge PIECE mit Abstand SPACE. CLOSE: Nahtzug schliessen, BEAD:
;; Raupen darstellen, BEVEL: Bleche bei V-Naehten anfasen. Mit WHOLE wird die ganze
;; Baugruppe TOP geschweisst, BASE und OTHERS zaehlen dann nicht.
(defun kn-run (a whole top base others gap level color broken piece space close bead bevel show)
  (let* ((*kn-show* show) (*kn-close* close) (*kn-bead* bead) (*kn-bevel* bevel) (*kn-raise* nil) (*kn-notes* nil) (*kn-why* nil) (*kn-error* nil) (a (* 1.0d0 a))
         (*kn-a* a)
         ;; 0.01 Zugabe, damit ein Spalt genau in Hoehe der Grenze noch zaehlt.
         (*kn-max-gap* (+ 0.01d0 (max 0.0d0 (or gap 1.0d0)))) (*kn-max-step* (+ 0.01d0 (max 0.0d0 (or level 1.0d0))))
         (others (if (listp others) others (list others)))
         (mode (sd-inq-geometry-mode))
         (wp (let ((w (sd-inq-curr-wp))) (and w (sd-inq-obj-pathname w))))
         (*kn-piece* (and broken piece (* 1.0d0 piece))) (*kn-space* (* 1.0d0 (or space 0.0d0))) (*kn-spaces* nil)
         (cp nil) (made nil) (done nil) (place nil) (fresh nil) (grooves nil))
    (when (and broken (not (and *kn-piece* (> *kn-piece* 0.5d0) (> *kn-space* 0.5d0))))
      (sd-display-error "Unterbrochene Naht: Bitte Nahtlaenge und Abstand groesser als 0.5 mm eingeben.")
      (return-from kn-run nil))
    (unless (and (> a 0.0d0) (if whole top (and base others)))
      (sd-display-error (if whole "Bitte Nahtdicke und Baugruppe angeben."
                          "Bitte Nahtdicke, Grundflaeche und mindestens eine Flaeche angeben."))
      (return-from kn-run nil))
    (let* ((top (and whole (sd-inq-obj-pathname top))) (result (if whole (kn-plan-assembly a top) (kn-plan a base others)))
           (plans (first result)) (owner (and plans (or top (kn-owner (second result))))))
      (when (and owner (not (kn-writable-p owner)))
        (kn-note (format nil "Die Baugruppe ~A ist schreibgeschuetzt." owner)) (setq plans nil))
      (when plans
        (setq cp (sd-set-model-checkpoint))
        (unwind-protect
            (progn
              (when (or (eq mode :real) (kn-do (geometry_mode :real)))
                (setq fresh (not (sd-pathname-to-obj (kn-child owner "SN"))) place (kn-weld-assembly owner))
                (dolist (plan plans) (setq made (append made (kn-build plan place))))
                ;; Nimmt ein vorhandenes, untrennbares SN keine Naht an, liegt sie daneben.
                (when (and (null made) (not fresh) (not (equal place owner)) (fboundp 'sd-inq-inseparable-p)
                           (sd-inq-inseparable-p (sd-pathname-to-obj place)))
                  (dolist (plan plans) (setq made (append made (kn-build plan owner))))
                  (when made (kn-note (format nil "In ~A konnte keine Naht angelegt werden. Naht abgelegt in: ~A" place owner))))
                ;; Ab hier bleibt die Naht, auch wenn Farbe oder Kennzeichnung scheitern.
                (setq done made)
                (when (and made color) (kn-color-parts made color))
                (when made
                  (dolist (plan plans) (when (fourth plan) (push (fourth plan) grooves)))
                  (dolist (g (reverse grooves)) (kn-bevel (first g) (second g) (if (equal place owner) owner (kn-parent (first made))))))
                (when (and made fresh (not (equal place owner))) (kn-mark-assembly place)))
              (unless made (kn-note (format nil "Creo konnte den Nahtkoerper nicht erzeugen: ~A" *kn-error*))))
          (progn
            (unless done (when cp (sd-return-to-model-checkpoint cp)))
            (kn-restore mode wp)))))
    (cond
      (made
       (kn-log (format nil "Schweissnaht V3_010: erzeugt ~A" made))
       (when (and *kn-show* (or whole *kn-notes*))
         (sd-display-message
           (kn-message (if whole (format nil "~D ~A erzeugt.~A" (length made) (if (cdr made) "Naehte" "Naht") (if *kn-notes* " Hinweis:" ""))
                         "Naht erzeugt. Hinweis:")
                       *kn-notes*)
           :title "Schweissnaht"))
       t)
      (t (sd-display-error (kn-message "Keine Schweissnaht erzeugt:" *kn-notes*)) nil))))

;; ----------------------------------------------------------------------
;; Dialog
;; ----------------------------------------------------------------------
(sd-defdialog 'schweissnaht
  :dialog-title "Schweissnaht"
  :toolbox-button t
  :variables
  '((dicke :value-type :length :title "Nahtdicke a" :initial-value 3.0)
    ;; Statt einzelner Flaechen eine ganze Baugruppe. Der Haken gilt nur fuer diesen
    ;; Aufruf, damit nicht aus Versehen alles geschweisst wird.
    (ganze :value-type :boolean :indicator-type :square :title "Ganze Baugruppe" :initial-value nil
           :prompt-text "Alle Bauteile einer Baugruppe schweissen, die sich beruehren"
           :after-input (progn (if ganze (setq grund nil flaechen nil) (setq baugruppe nil))
                               (sd-set-variable-status 'baugruppe :enable ganze :optional (not ganze))
                               (sd-set-variable-status 'grund :enable (not ganze) :optional ganze)
                               (sd-set-variable-status 'flaechen :enable (not ganze) :optional ganze)
                               (sd-set-variable-status 'schliessen :enable (not ganze))))
    (baugruppe :value-type :assembly :title "Baugruppe" :initial-value nil :initial-enable nil :initial-optional t :modifies nil
               :prompt-text "Baugruppe waehlen, deren Bauteile verschweisst werden")
    (grund :selection (*sd-face-seltype*) :title "Grundflaeche"
           :prompt-text "Flaeche waehlen, auf die geschweisst wird (eben oder gebogen)")
    (flaechen :selection (*sd-face-seltype*) :multiple-items t :title "Flaechen"
              :prompt-text "Eine oder mehrere Flaechen waehlen, im Winkel zur Grundflaeche oder parallel daneben")
    ;; Creo merkt sich die letzten Einstellungen, auch nach einem Neustart.
    (spalt :value-type :length :title "Max. Spalt" :initial-value 1.0 :persistent-data-storage :simple
           :prompt-text "Groesster Abstand zwischen den Bauteilen, bei dem noch eine Naht entsteht")
    (versatz :value-type :length :title "Max. Versatz" :initial-value 1.0 :persistent-data-storage :simple
             :prompt-text "Groesster Hoehenunterschied zwischen zwei parallelen Flaechen nebeneinander")
    ;; Die Farbe NIL heisst: wie von Creo vorgegeben.
    (farbe :value-type :rgb-color :title "Farbe" :initial-value nil :initial-optional t :include-none-item t
           :persistent-data-storage :simple :prompt-text "Farbe der Naht, None = von Creo vorgegeben")
    (unterbrochen :value-type :boolean :indicator-type :square :title "Unterbrochene Naht"
                  :initial-value nil :persistent-data-storage :simple
                  ;; Creo fuehrt das auch beim Einsetzen des gemerkten Wertes aus.
                  :after-input (progn (sd-set-variable-status 'nahtlaenge :enable unterbrochen)
                                      (sd-set-variable-status 'abstand :enable unterbrochen)))
    (nahtlaenge :value-type :positive-length :title "Nahtlaenge" :initial-value 50.0 :initial-enable nil
                :persistent-data-storage :simple :prompt-text "Laenge der einzelnen Nahtstuecke")
    (abstand :value-type :positive-length :title "Abstand" :initial-value 50.0 :initial-enable nil
             :persistent-data-storage :simple :prompt-text "Freie Laenge zwischen zwei Nahtstuecken")
    (schliessen :value-type :boolean :indicator-type :square :title "Nahtzug schliessen"
                :initial-value t :persistent-data-storage :simple
                :prompt-text "Bei mehreren Flaechen: fehlende Flaechen ergaenzen, ueberstehende Naht entfernen")
    (raupen :value-type :boolean :indicator-type :square :title "Realistische Darstellung"
            :initial-value nil :persistent-data-storage :simple :prompt-text "Raupen auf der Naht darstellen")
    (fase :value-type :boolean :indicator-type :square :title "Fase erstellen"
          :initial-value nil :persistent-data-storage :simple
          :prompt-text "V-Naht: das Material der Bleche entfernen, das in der Naht liegt")
    (meldungen :value-type :boolean :indicator-type :square :title "Meldungen anzeigen"
               :initial-value t :persistent-data-storage :simple))
  :ok-action '(kn-run dicke ganze baugruppe grund flaechen spalt versatz farbe unterbrochen nahtlaenge abstand
                       schliessen raupen fase meldungen))

;; ----------------------------------------------------------------------
;; Annotation: gleiche Schraffur fuer alle Schweissnaehte
;; Creo kennt keine feste Schraffur je Teil. Deshalb werden die Teile, deren
;; Name mit Schweissnaht_ beginnt, in der Zeichnung gesucht und umgestellt.
;; ----------------------------------------------------------------------
;; Makros fuer Creo Elements/Direct Drafting. Winkel in rad, Abstand in mm auf dem
;; Blatt, Farbe als r,g,b oder 0.
(defparameter *kn-hatch-macros*
  (list
    ;; Ein Teil umstellen. Der Abstand gilt auf dem Blatt, also durch den Massstab
    ;; der Ansicht teilen, wie es Creo selbst macht.
    (concatenate 'string
      "DEFINE Kn_hatch_part PARAMETER Kn_u PARAMETER Kn_a PARAMETER Kn_d PARAMETER Kn_c"
      " LET View_scale_factor 1 TRAP_ERROR Get_view_scale_for_hatch Kn_u"
      " IF (CHECK_ERROR) LET View_scale_factor 1 END_IF"
      " EDIT_PART Kn_u CHANGE_HATCH_ANGLE Kn_a ALL END"
      " CHANGE_HATCH_DIST (Kn_d / View_scale_factor) ALL END"
      " IF ((TYPE Kn_c) = PNT3) CHANGE_HATCH_COLOR RGB_COLOR Kn_c ALL END END_IF END_DEFINE")
    ;; Zeile der Teileliste, z.B. "   Schweissnaht_1 [~3572] [1:10]"
    (concatenate 'string
      "DEFINE Kn_hatch_row PARAMETER Kn_s PARAMETER Kn_a PARAMETER Kn_d PARAMETER Kn_c"
      " LOCAL Kn_p LOCAL Kn_t"
      " IF ((POS Kn_s 'Schweissnaht_') > 0) LET Kn_p (POS Kn_s '[~')"
      " LET Kn_t (SUBSTR Kn_s (Kn_p + 1) ((LEN Kn_s) - Kn_p))"
      " LET Kn_t (SUBSTR Kn_t 1 ((POS Kn_t ']') - 1))"
      " Kn_hatch_part Kn_t Kn_a Kn_d Kn_c END_IF END_DEFINE")
    (concatenate 'string
      "DEFINE Kn_hatch_all PARAMETER Kn_a PARAMETER Kn_d PARAMETER Kn_c"
      " LOCAL Kn_old LOCAL Kn_n LOCAL Kn_x LOCAL Kn_y"
      " INQ_PART NO_UNIQUE_LIST '.' LET Kn_old (INQ 302)"
      " INQ_ENV 6 LET Kn_y (Kn_d / (INQ 2)) LET Kn_x (Kn_a / (INQ 3))"
      " PARTS_LIST_FORMAT ENHANCED PARTS_LIST TREE LTAB 'kn_parts' LET Kn_n (LTAB_ROWS 'kn_parts')"
      " WHILE (Kn_n > 0) Kn_hatch_row (READ_LTAB 'kn_parts' Kn_n 1) Kn_x Kn_y Kn_c"
      " LET Kn_n (Kn_n - 1) END_WHILE EDIT_PART Kn_old END_DEFINE")))

(defun kn-hatch-command (angle dist color)
  (let ((rgb (and color (sd-color-to-rgb color))))
    (format nil "Kn_hatch_all ~,6F ~,6F ~A" (kn-rad angle) dist
            (if rgb (format nil "~,4F,~,4F,~,4F" (gpnt3d_x rgb) (gpnt3d_y rgb) (gpnt3d_z rgb)) "0"))))

;; Schraffur aller Naehte der Zeichnung setzen; liefert T, wenn die Befehle
;; abgeschickt wurden.
(defun kn-hatch (angle dist color)
  (when (and (fboundp 'sd-execute-annotator-command) (fboundp 'sd-am-inq-all-sheets) (sd-am-inq-all-sheets))
    (dolist (cmd (append *kn-hatch-macros* (list (kn-hatch-command angle dist color))) t)
      (sd-execute-annotator-command :cmd cmd))))

(defun kn-hatch-run (angle dist color)
  (cond
    ((not (and angle dist (> dist 0.0))) (sd-display-error "Bitte Winkel und Abstand der Schraffur eingeben.") nil)
    ((kn-hatch angle dist color) t)
    (t (sd-display-error "Bitte zuerst in Annotation eine Zeichnung oeffnen.") nil)))

;; Nach jeder Aktualisierung einer Ansicht, wenn im Dialog so eingestellt.
(defun kn-hatch-event (&rest args)
  (declare (ignore args))
  (labels ((kn-stored (name default) (sd-get-pds-variable-value 'schweissnaht_schraffur nil name default)))
    (when (kn-stored 'automatisch nil)
      (kn-hatch (kn-stored 'winkel 45.0) (kn-stored 'linien 1.0) (kn-stored 'farbe nil)))))

(when (fboundp 'sd-subscribe-event)
  (dolist (event '("*DOCU-POST-UPDATE-VIEW-EVENT*" "*DOCU-POST-UPDATE-ALL-EVENT*"))
    (sd-unsubscribe-event event 'kn-hatch-event)
    (sd-subscribe-event event 'kn-hatch-event)))

(sd-defdialog 'schweissnaht_schraffur
  :dialog-title "Schraffur der Naehte"
  :module "ANNOTATION"
  :toolbox-button t
  :variables
  '((winkel :value-type :number :title "Winkel (Grad)" :initial-value 45.0 :persistent-data-storage :simple)
    (linien :value-type :positive-length :title "Linienabstand" :initial-value 1.0 :persistent-data-storage :simple
            :prompt-text "Abstand der Schraffurlinien auf dem Blatt")
    (farbe :value-type :rgb-color :title "Farbe" :initial-value nil :initial-optional t :include-none-item t
           :persistent-data-storage :simple :prompt-text "Farbe der Schraffur, None = nicht aendern")
    (automatisch :value-type :boolean :indicator-type :square :title "Immer nach dem Aktualisieren"
                 :initial-value nil :persistent-data-storage :simple))
  :ok-action '(kn-hatch-run winkel linien farbe))
