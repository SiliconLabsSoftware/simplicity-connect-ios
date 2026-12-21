//
//  SILWifiCommissioningPasswordPopup.swift
//  BlueGecko
//
//  Created by Grzegorz Janosz on 25/11/2021.
//  Copyright © 2021 SiliconLabs. All rights reserved.
//

protocol SILWifiCommissioningPasswordPopupDelegate: class {
    func didTappedOKButton(accessPoint: SILWifiCommissioningAccessPoint, password: String)
    func didTappedCancelButton()
    func didEnterInvalidPassword(accessPoint: SILWifiCommissioningAccessPoint)
}

class SILWifiCommissioningPasswordPopup: UIViewController {
    
    @IBOutlet weak var accessPointNameLabel: UILabel!
    @IBOutlet weak var passwordTextField: UITextField!
    @IBOutlet weak var cancelButton: UIButton!
    @IBOutlet weak var okButton: UIButton!
    
    @IBOutlet weak var eyeButton: UIButton!
  
    var delegate: SILWifiCommissioningPasswordPopupDelegate?
    var accessPoint: SILWifiCommissioningAccessPoint!
    var isPassSecureText: Bool = false
    
    override var preferredContentSize: CGSize {
        get {
            if UIDevice.current.userInterfaceIdiom == .pad {
                return CGSize(width: 400, height: 200)
            } else {
                return CGSize(width: 300, height: 200)
            }
        }
        set {
            super.preferredContentSize = newValue
        }
    }
    
    //MARK: View Controller LifeCycle Methods
    
    override func viewDidLoad() {
        super.viewDidLoad()
        self.navigationController?.navigationBar.isHidden = true
        self.accessPointNameLabel.text = accessPoint.name
        isPassSecureText = false

        setupPasswordTextFieldBorder()
    }

    private func setupPasswordTextFieldBorder() {
        passwordTextField.borderStyle = .none
        passwordTextField.layer.borderColor = UIColor.sil_boulder().cgColor
        passwordTextField.layer.borderWidth = 1.0
        passwordTextField.layer.cornerRadius = 6.0
        passwordTextField.layer.masksToBounds = true

        let leftPaddingView = UIView(frame: CGRect(x: 0, y: 0, width: 10, height: passwordTextField.frame.height))
        passwordTextField.leftView = leftPaddingView
        passwordTextField.leftViewMode = .always
    }
    
    func showWrongPasswordAlert() {
        self.showToast(message: "Invalid password!", toastType: .disconnectionError, completion: {})
    }
    
    private func dismissKeyBoard() {
        self.view.endEditing(true)
    }
    
    private func enterPassword() {
        self.dismissKeyBoard()
        
        guard let password = self.passwordTextField.text?.trimmingCharacters(in: .whitespacesAndNewlines), !password.isEmpty else {
            self.showWrongPasswordAlert()
            self.delegate?.didEnterInvalidPassword(accessPoint: self.accessPoint)
            self.view.endEditing(true)
            return
        }
        self.dismiss(animated: true, completion: nil)
        self.delegate?.didTappedOKButton(accessPoint: self.accessPoint, password: password)
    }
    
    //MARK:ACTION METHOD
    
    @IBAction func didTappedCancelBtn(_ sender: Any) {
        self.delegate?.didTappedCancelButton()
    }
    
    @IBAction func didTappedOKBtn(_ sender: Any) {
        self.enterPassword()
    }
    @IBAction func secureTextBtn(_ sender: Any){
        if (isPassSecureText){
            passwordTextField.isSecureTextEntry = true
            eyeButton.clipsToBounds = true
            eyeButton.contentMode = .scaleAspectFill
            // Use setBackgroundImage or setImage
            eyeButton.setBackgroundImage(UIImage(named: "eye_hide"), for: .normal)
            isPassSecureText = false
        } else {
            passwordTextField.isSecureTextEntry = false
            eyeButton.clipsToBounds = true
            eyeButton.contentMode = .scaleAspectFill
            // Use setBackgroundImage or setImage
            eyeButton.setBackgroundImage(UIImage(named: "eye_view"), for: .normal)
            isPassSecureText = true
        }
    }
}

//MARK: UITextFieldDelegate

extension SILWifiCommissioningPasswordPopup: UITextFieldDelegate {
    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.enterPassword()
        return true
    }
}
