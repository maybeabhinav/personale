package com.abhinavgpt.server.controller;

import com.abhinavgpt.server.dto.Invoice;
import com.abhinavgpt.server.dto.InvoicePage;
import com.abhinavgpt.server.dto.InvoiceRequest;
import com.abhinavgpt.server.dto.InvoiceState;
import com.abhinavgpt.server.service.InvoiceService;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.PutMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.time.Instant;
import java.time.ZoneId;
import java.util.List;

@RestController
@RequestMapping("/api/invoices")
public class InvoiceController {

    private final InvoiceService invoices;

    public InvoiceController(InvoiceService invoices) {
        this.invoices = invoices;
    }

    @GetMapping
    public List<Invoice> list() {
        return invoices.list();
    }

    @GetMapping("/{id}/page")
    public InvoicePage page(@PathVariable long id) {
        return new InvoicePage(invoices.page(id));
    }

    @PostMapping
    public Invoice create(@RequestBody InvoiceRequest request) {
        return invoices.create(request, ZoneId.systemDefault(), Instant.now());
    }

    @PutMapping("/{id}")
    public Invoice update(@PathVariable long id, @RequestBody InvoiceState state) {
        return invoices.update(id, state, Instant.now());
    }

    @DeleteMapping("/{id}")
    @ResponseStatus(HttpStatus.NO_CONTENT)
    public void delete(@PathVariable long id) {
        invoices.delete(id, Instant.now());
    }
}
