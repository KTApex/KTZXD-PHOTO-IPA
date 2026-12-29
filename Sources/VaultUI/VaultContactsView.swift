import SwiftUI

struct VaultContactsView: View {
    @EnvironmentObject var vault: VaultStore

    @State private var showAddSheet: Bool = false
    @State private var name: String = ""
    @State private var phone: String = ""
    @State private var email: String = ""
    @State private var note: String = ""

    var body: some View {
        VStack(spacing: 0) {
            if vault.manifest.contacts.isEmpty {
                Spacer()
                VStack(spacing: 10) {
                    Image(systemName: "person.crop.circle.badge.exclamationmark")
                        .font(.system(size: 46))
                        .foregroundColor(.secondary)
                    Text("No Private Contacts")
                        .font(.headline)
                    Text("Keep hidden phone numbers out of iOS Contacts. Call, SMS, or WhatsApp directly from inside the vault.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Button("Add Private Contact") { showAddSheet = true }
                        .buttonStyle(.borderedProminent)
                }
                Spacer()
            } else {
                List {
                    ForEach(vault.manifest.contacts) { contact in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(contact.name)
                                .font(.headline)
                            if !contact.phone.isEmpty {
                                Text(contact.phone)
                                    .font(.subheadline.monospaced())
                                    .foregroundColor(.secondary)
                            }
                            if !contact.email.isEmpty {
                                Text(contact.email)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if !contact.note.isEmpty {
                                Text(contact.note)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }
                            if !contact.phone.isEmpty {
                                HStack(spacing: 14) {
                                    let digits = contact.phone.filter { $0.isNumber || $0 == "+" }
                                    if let callURL = URL(string: "tel://\(digits)") {
                                        Link(destination: callURL) {
                                            Label("Call", systemImage: "phone.fill")
                                                .font(.caption.weight(.semibold))
                                        }
                                    }
                                    if let smsURL = URL(string: "sms:\(digits)") {
                                        Link(destination: smsURL) {
                                            Label("SMS", systemImage: "message.fill")
                                                .font(.caption.weight(.semibold))
                                        }
                                    }
                                    let waDigits = contact.phone.filter(\.isNumber)
                                    if let waURL = URL(string: "https://wa.me/\(waDigits)") {
                                        Link(destination: waURL) {
                                            Label("WhatsApp", systemImage: "bubble.left.fill")
                                                .font(.caption.weight(.semibold))
                                                .foregroundColor(.green)
                                        }
                                    }
                                }
                                .padding(.top, 2)
                            }
                        }
                        .padding(.vertical, 4)
                        .swipeActions {
                            Button(role: .destructive) {
                                vault.deleteContact(contact)
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .scrollContentBackground(.hidden)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            if !vault.manifest.contacts.isEmpty {
                Button {
                    showAddSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.title2.weight(.bold))
                        .foregroundColor(.white)
                        .padding(16)
                        .background(Color.blue)
                        .clipShape(Circle())
                        .shadow(radius: 5)
                }
                .padding()
            }
        }
        .sheet(isPresented: $showAddSheet) {
            NavigationStack {
                Form {
                    TextField("Name", text: $name)
                    TextField("Phone Number", text: $phone)
                        .keyboardType(.phonePad)
                    TextField("Email (optional)", text: $email)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                    TextField("Private Note (optional)", text: $note)
                }
                .navigationTitle("New Private Contact")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Cancel") { showAddSheet = false }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Save") {
                            vault.addContact(name: name, phone: phone, email: email, note: note)
                            name = ""; phone = ""; email = ""; note = ""
                            showAddSheet = false
                        }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }
    }
}
