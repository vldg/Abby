object FormAbbyDemo: TFormAbbyDemo
  Left = 0
  Top = 0
  Caption = 'Abby SDK demo'
  ClientHeight = 421
  ClientWidth = 545
  Color = clBtnFace
  Font.Charset = DEFAULT_CHARSET
  Font.Color = clWindowText
  Font.Height = -12
  Font.Name = 'Segoe UI'
  Font.Style = []
  Position = poScreenCenter
  OnCreate = FormCreate
  OnDestroy = FormDestroy
  TextHeight = 15
  object lblKey: TLabel
    Left = 16
    Top = 16
    Width = 72
    Height = 15
    Caption = 'Abby API key'
  end
  object edtKey: TEdit
    Left = 16
    Top = 37
    Width = 513
    Height = 23
    PasswordChar = '*'
    TabOrder = 0
  end
  object btnCompany: TButton
    Left = 16
    Top = 72
    Width = 130
    Height = 30
    Caption = 'Company of the key'
    TabOrder = 1
    OnClick = btnCompanyClick
  end
  object btnContacts: TButton
    Left = 160
    Top = 72
    Width = 130
    Height = 30
    Caption = 'List contacts'
    TabOrder = 2
    OnClick = btnContactsClick
  end
  object memoLog: TMemo
    Left = 16
    Top = 116
    Width = 513
    Height = 289
    ReadOnly = True
    ScrollBars = ssVertical
    TabOrder = 3
  end
end
