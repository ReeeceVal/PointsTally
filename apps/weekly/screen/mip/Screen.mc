//! What depends on the watch's kind of screen (#022), here for MIP ones, which have 64 colours and would show it in stripes.
//! monkey.jungle chooses between screen/amoled, screen/mip and screen/hands.
(:glance)
module Screen {

    //! Whether a bar can run smoothly from one colour to another.
    const GRADIENTS = false;

    //! Whether a QR code can be scanned: a watch with real hands has them across it (#261).
    const SCANS = true;
}
