//! What depends on the watch's kind of screen (#022), here for the full-colour one under a watch's real hands.
//! monkey.jungle chooses between screen/amoled, screen/mip and screen/hands.
(:glance)
module Screen {

    //! Whether a bar can run smoothly from one colour to another.
    const GRADIENTS = true;

    //! Whether a QR code can be scanned: a watch with real hands has them across it (#261).
    const SCANS = false;
}
